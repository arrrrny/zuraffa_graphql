import 'dart:async';

import 'package:graphql_plus/graphql_plus.dart';
import 'package:zuraffa_core/zuraffa_core.dart';

/// Capability port for GraphQL operations.
///
/// A port is the seam an application depends on instead of the transport
/// itself: every method takes the trailing [ZfaContext] of the v8 contract and
/// answers `Future<Result<T, AppFailure>>` (or a `Stream` that emits the
/// unwrapped [AppFailure] on `onError`). No v7 vocabulary crosses it.
abstract interface class GraphqlPort {
  /// Runs [document] as a query and parses its data with [parse].
  Future<Result<T, AppFailure>> query<T>(
    String document, {
    Map<String, dynamic> variables,
    required ZfaContext context,
    required T Function(Map<String, dynamic> data) parse,
  });

  /// Runs [document] as a mutation and parses its data with [parse].
  Future<Result<T, AppFailure>> mutate<T>(
    String document, {
    Map<String, dynamic> variables,
    required ZfaContext context,
    required T Function(Map<String, dynamic> data) parse,
  });

  /// Runs [document] as a subscription, emitting one parsed value per event.
  ///
  /// Transport and parse errors arrive on the stream's `onError` channel as a
  /// bare [AppFailure], and a mid-stream abort closes the stream.
  Stream<Result<T, AppFailure>> subscribe<T>(
    String document, {
    Map<String, dynamic> variables,
    required ZfaContext context,
    required T Function(Map<String, dynamic> data) parse,
  });
}

/// [GraphqlPort] over a `graphql_plus` [GraphQLClient].
///
/// The adapter is the only place transport exceptions are normalized: every
/// failure is mapped to the v8 taxonomy ([NetworkFailure], [TimeoutFailure],
/// [UnauthenticatedFailure], [PolicyDeniedFailure]) and never escapes raw.
final class GraphqlClientAdapter implements GraphqlPort {
  const GraphqlClientAdapter(this._client);

  final GraphQLClient _client;

  @override
  Future<Result<T, AppFailure>> query<T>(
    String document, {
    Map<String, dynamic> variables = const {},
    required ZfaContext context,
    required T Function(Map<String, dynamic> data) parse,
  }) {
    return _run(
      context,
      () => _client.query(
        QueryOptions(document: gql(document), variables: variables),
      ),
      parse,
    );
  }

  @override
  Future<Result<T, AppFailure>> mutate<T>(
    String document, {
    Map<String, dynamic> variables = const {},
    required ZfaContext context,
    required T Function(Map<String, dynamic> data) parse,
  }) {
    return _run(
      context,
      () => _client.mutate(
        MutationOptions(document: gql(document), variables: variables),
      ),
      parse,
    );
  }

  @override
  Stream<Result<T, AppFailure>> subscribe<T>(
    String document, {
    Map<String, dynamic> variables = const {},
    required ZfaContext context,
    required T Function(Map<String, dynamic> data) parse,
  }) async* {
    final abort = context.abortFailure;
    if (abort != null) {
      yield Err<T, AppFailure>(abort);
      return;
    }
    yield* _client
        .subscribe(
          SubscriptionOptions(document: gql(document), variables: variables),
        )
        .map((result) => _parse(result, parse))
        .transform(
          StreamTransformer<
            Result<T, AppFailure>,
            Result<T, AppFailure>
          >.fromHandlers(
            handleError: (error, stackTrace, sink) =>
                sink.addError(AppFailure.from(error, stackTrace)),
          ),
        );
  }

  Future<Result<T, AppFailure>> _run<T>(
    ZfaContext context,
    Future<QueryResult> Function() request,
    T Function(Map<String, dynamic> data) parse,
  ) async {
    final abort = context.abortFailure;
    if (abort != null) return Err<T, AppFailure>(abort);
    try {
      return _parse<T>(await request(), parse);
    } on TimeoutException catch (error) {
      return Err<T, AppFailure>(TimeoutFailure(message: error.toString()));
    } catch (error, stackTrace) {
      return Err<T, AppFailure>(AppFailure.from(error, stackTrace));
    }
  }

  Result<T, AppFailure> _parse<T>(
    QueryResult result,
    T Function(Map<String, dynamic> data) parse,
  ) {
    if (result.hasException) {
      final exception = result.exception;
      String? vendorCode;
      if (exception is OperationException) {
        final errors = exception.graphqlErrors;
        if (errors.isNotEmpty) {
          vendorCode = errors.first.extensions?['code']?.toString();
        }
      }
      return Err<T, AppFailure>(
        NetworkFailure(
          message: exception.toString(),
          reason: NetworkFailureReason.protocol,
          vendorCode: vendorCode,
        ),
      );
    }
    final data = result.data;
    if (data == null) {
      return Err<T, AppFailure>(
        const UnexpectedFailure(message: 'No data returned'),
      );
    }
    try {
      return Ok<T, AppFailure>(parse(data));
    } catch (error) {
      return Err<T, AppFailure>(
        UnexpectedFailure(message: 'Parse error: $error'),
      );
    }
  }
}
