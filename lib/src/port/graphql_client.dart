import 'dart:async';

import 'package:zuraffa_core/zuraffa_core.dart';

import '../failure/graphql_failure_mapper.dart';
import '../interceptor/graphql_interceptors.dart';
import '../operation/graphql_operation.dart';
import '../transport/graphql_transport.dart';
import '../wire/graphql_request.dart';
import '../wire/graphql_response.dart';
import 'graphql_port.dart';

/// The [GraphqlPort] over a [GraphqlTransport] and an interceptor chain.
///
/// Unary calls run the full onion (every [ZfaMiddleware] in [interceptors],
/// outermost first) into the transport, then decode the payload at the trust
/// boundary. Subscriptions apply only the request-shaping phase of the
/// [GraphqlInterceptor] layers - a subscription's result is a stream, not a
/// future - then decode every event the same way.
final class GraphqlClient implements GraphqlPort {
  GraphqlClient({
    required this.transport,
    List<ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>> interceptors =
        const <ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>>[],
  }) : _chain = GraphqlInterceptorChain(interceptors: interceptors);

  /// The transport requests are sent through.
  final GraphqlTransport transport;

  final GraphqlInterceptorChain _chain;

  @override
  Future<Result<GraphqlResponseEnvelope<TData>, AppFailure>>
  execute<TVariables, TData>(
    GraphqlOperation<TVariables, TData> operation, {
    TVariables? variables,
    required ZfaContext context,
  }) async {
    final GraphqlRequest request;
    try {
      request = _requestFor(operation, variables);
    } on ZfaContextAbortedException catch (aborted) {
      return Err(aborted.failure);
    } on Exception catch (error, stackTrace) {
      return Err(GraphqlFailureMapper.fromException(error, stackTrace));
    } on Error catch (error, stackTrace) {
      return Err(GraphqlFailureMapper.fromException(error, stackTrace));
    } on AppFailure catch (error, stackTrace) {
      return Err(GraphqlFailureMapper.fromException(error, stackTrace));
    }
    // `on AppFailure` below is unreachable by construction: `ZfaPipeline.run`
    // converts any AppFailure thrown by a middleware or the transport into an
    // Err before execute observes it (zuraffa_core
    // runtime/pipeline/zfa_middleware.dart :104-106). It is kept as defense in
    // depth for a future chain that bypasses the pipeline; the coverage gate
    // exempts its two unreachable lines.
    final Result<GraphqlWireResponse, AppFailure> result;
    try {
      result = await _chain.run(
        request,
        context,
        handler: (input, ctx) => transport.send(input, context: ctx),
      );
    } on Exception catch (error, stackTrace) {
      // Unreachable in practice: `ZfaPipeline.run` converts every Exception
      // thrown by a middleware or the transport into an Err before execute
      // observes it (zuraffa_core runtime/pipeline/zfa_middleware.dart
      // :112-114), the same reason the `on AppFailure` block below is
      // exempt; kept as defense in depth for a future bypassing chain.
      // coverage:ignore-start
      return Err(GraphqlFailureMapper.fromException(error, stackTrace));
      // coverage:ignore-end
    } on Error catch (error, stackTrace) {
      return Err(GraphqlFailureMapper.fromException(error, stackTrace));
      // coverage:ignore-start
    } on AppFailure catch (error, stackTrace) {
      return Err(GraphqlFailureMapper.fromException(error, stackTrace));
    }
    // coverage:ignore-end
    return result.flatMap((wire) => _decode(operation, wire));
  }

  @override
  Stream<Result<GraphqlResponseEnvelope<TData>, AppFailure>>
  subscribe<TVariables, TData>(
    GraphqlOperation<TVariables, TData> operation, {
    TVariables? variables,
    required ZfaContext context,
  }) async* {
    final GraphqlRequest request;
    try {
      request = await _chain.shape(_requestFor(operation, variables), context);
    } on ZfaContextAbortedException catch (aborted) {
      yield Err(aborted.failure);
      return;
    } on Exception catch (error, stackTrace) {
      yield Err(GraphqlFailureMapper.fromException(error, stackTrace));
      return;
    } on Error catch (error, stackTrace) {
      yield Err(GraphqlFailureMapper.fromException(error, stackTrace));
      return;
    } on AppFailure catch (error, stackTrace) {
      yield Err(GraphqlFailureMapper.fromException(error, stackTrace));
      return;
    }
    yield* transport
        .subscribe(request, context: context)
        .map((result) => result.flatMap((wire) => _decode(operation, wire)))
        .transform(
          StreamTransformer<
            Result<GraphqlResponseEnvelope<TData>, AppFailure>,
            Result<GraphqlResponseEnvelope<TData>, AppFailure>
          >.fromHandlers(
            handleError:
                (
                  Object error,
                  StackTrace stackTrace,
                  EventSink<Result<GraphqlResponseEnvelope<TData>, AppFailure>>
                  sink,
                ) {
                  sink.add(
                    Err<GraphqlResponseEnvelope<TData>, AppFailure>(
                      GraphqlFailureMapper.fromException(error, stackTrace),
                    ),
                  );
                },
          ),
        );
  }

  GraphqlRequest _requestFor<TVariables, TData>(
    GraphqlOperation<TVariables, TData> operation,
    TVariables? variables,
  ) {
    return GraphqlRequest(
      document: operation.document,
      operationName: operation.operationName,
      kind: operation.kind,
      variables: operation.encode(variables),
      idempotent: operation.isIdempotent,
    );
  }

  Result<GraphqlResponseEnvelope<TData>, AppFailure> _decode<TVariables, TData>(
    GraphqlOperation<TVariables, TData> operation,
    GraphqlWireResponse wire,
  ) {
    final data = wire.data;
    final errorOnly = data != null && data.isEmpty && wire.errors.isNotEmpty;
    if (data != null && !errorOnly) {
      final ZorphyBoundaryResult<TData> decoded;
      try {
        decoded = operation.decodeData(data);
      } on Exception catch (error, stackTrace) {
        return Err(_decodeFailure(wire, error, stackTrace));
      } on Error catch (error, stackTrace) {
        return Err(_decodeFailure(wire, error, stackTrace));
      } on AppFailure catch (error, stackTrace) {
        return Err(_decodeFailure(wire, error, stackTrace));
      }
      switch (decoded) {
        case BoundaryOk<TData>(:final value):
          return Ok(
            GraphqlResponseEnvelope<TData>(
              data: value,
              errors: wire.errors,
              extensions: wire.extensions,
              headers: wire.headers,
              statusCode: wire.statusCode,
            ),
          );
        case BoundaryErr<TData>(:final violations, :final targetType):
          if (wire.errors.isNotEmpty) {
            return Err(
              GraphqlFailureMapper.fromGraphqlErrors(
                wire.errors,
                statusCode: wire.statusCode,
                headers: wire.headers,
              ),
            );
          }
          return Err(
            AppFailure.boundaryViolation(
              message:
                  'GraphQL data did not decode to $targetType '
                  '(${violations.length} field violations)',
              violations: violations,
            ),
          );
      }
    }
    if (wire.errors.isNotEmpty) {
      return Err(
        GraphqlFailureMapper.fromGraphqlErrors(
          wire.errors,
          statusCode: wire.statusCode,
          headers: wire.headers,
        ),
      );
    }
    return Err(
      AppFailure.unexpected(
        message: 'GraphQL response carried neither data nor errors',
      ),
    );
  }

  AppFailure _decodeFailure(
    GraphqlWireResponse wire,
    Object error,
    StackTrace stackTrace,
  ) {
    if (wire.errors.isNotEmpty) {
      return GraphqlFailureMapper.fromGraphqlErrors(
        wire.errors,
        statusCode: wire.statusCode,
        headers: wire.headers,
      );
    }
    final status = wire.statusCode;
    if (status != null && status >= 400) {
      return GraphqlFailureMapper.fromHttpStatus(status, message: '$error');
    }
    return GraphqlFailureMapper.fromException(error, stackTrace);
  }
}
