/// The testing surface of `zuraffa_graphql`: scripted and recording ports.
///
/// Like the kernel's testing barrel this library depends on no test runner -
/// it hands back plain Dart objects a test drives however it likes.
library;

import 'package:zuraffa_core/zuraffa_core.dart';

import 'src/operation/graphql_operation.dart';
import 'src/port/graphql_port.dart';
import 'src/wire/graphql_response.dart';

/// One call a [RecordingGraphqlPort] observed.
final class GraphqlCall {
  const GraphqlCall({
    required this.document,
    required this.operationName,
    required this.kind,
    required this.variables,
    required this.subscribed,
  });

  /// The GraphQL document that was run.
  final String document;

  /// The operation name, when the operation carried one.
  final String? operationName;

  /// The kind of operation.
  final GraphqlOperationKind kind;

  /// The encoded wire variables.
  final Map<String, Object?> variables;

  /// Whether this call was a subscription.
  final bool subscribed;
}

/// A scripted [GraphqlPort] for tests.
///
/// It answers every unary call with the same scripted [response] (or
/// [failure]), optionally after a [delay], and records the documents it was
/// asked to run. Subscriptions answer the scripted [streamResponses] in order.
final class FakeGraphqlPort implements GraphqlPort {
  FakeGraphqlPort({
    GraphqlResponseEnvelope<Object?>? response,
    this.failure,
    this.delay = Duration.zero,
    List<GraphqlResponseEnvelope<Object?>>? streamResponses,
  }) : response =
           response ?? const GraphqlResponseEnvelope<Object?>(data: null),
       streamResponses =
           streamResponses ??
           <GraphqlResponseEnvelope<Object?>>[
             response ?? const GraphqlResponseEnvelope<Object?>(data: null),
           ];

  /// The envelope every unary call answers.
  final GraphqlResponseEnvelope<Object?> response;

  /// The failure every call answers instead of [response], when set.
  final AppFailure? failure;

  /// A delay before every answer.
  final Duration delay;

  /// The envelopes a subscription emits.
  final List<GraphqlResponseEnvelope<Object?>> streamResponses;

  /// Every unary document that was run.
  final List<String> executedDocuments = <String>[];

  /// Every subscription document that was opened.
  final List<String> subscribedDocuments = <String>[];

  @override
  Future<Result<GraphqlResponseEnvelope<TData>, AppFailure>>
  execute<TVariables, TData>(
    GraphqlOperation<TVariables, TData> operation, {
    TVariables? variables,
    required ZfaContext context,
  }) async {
    executedDocuments.add(operation.document);
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    final failure = this.failure;
    if (failure != null) {
      return Err<GraphqlResponseEnvelope<TData>, AppFailure>(failure);
    }
    return Ok<GraphqlResponseEnvelope<TData>, AppFailure>(
      response.cast<TData>(),
    );
  }

  @override
  Stream<Result<GraphqlResponseEnvelope<TData>, AppFailure>>
  subscribe<TVariables, TData>(
    GraphqlOperation<TVariables, TData> operation, {
    TVariables? variables,
    required ZfaContext context,
  }) async* {
    subscribedDocuments.add(operation.document);
    for (final envelope in streamResponses) {
      if (delay > Duration.zero) await Future<void>.delayed(delay);
      final failure = this.failure;
      if (failure != null) {
        yield Err<GraphqlResponseEnvelope<TData>, AppFailure>(failure);
        return;
      }
      yield Ok<GraphqlResponseEnvelope<TData>, AppFailure>(
        envelope.cast<TData>(),
      );
    }
  }
}

/// A [GraphqlPort] that records every call and delegates the answer.
final class RecordingGraphqlPort implements GraphqlPort {
  RecordingGraphqlPort(this.delegate);

  /// The port the answer comes from.
  final GraphqlPort delegate;

  /// Every call, in order.
  final List<GraphqlCall> calls = <GraphqlCall>[];

  @override
  Future<Result<GraphqlResponseEnvelope<TData>, AppFailure>>
  execute<TVariables, TData>(
    GraphqlOperation<TVariables, TData> operation, {
    TVariables? variables,
    required ZfaContext context,
  }) {
    calls.add(
      GraphqlCall(
        document: operation.document,
        operationName: operation.operationName,
        kind: operation.kind,
        variables: operation.encode(variables),
        subscribed: false,
      ),
    );
    return delegate.execute(operation, variables: variables, context: context);
  }

  @override
  Stream<Result<GraphqlResponseEnvelope<TData>, AppFailure>>
  subscribe<TVariables, TData>(
    GraphqlOperation<TVariables, TData> operation, {
    TVariables? variables,
    required ZfaContext context,
  }) {
    calls.add(
      GraphqlCall(
        document: operation.document,
        operationName: operation.operationName,
        kind: operation.kind,
        variables: operation.encode(variables),
        subscribed: true,
      ),
    );
    return delegate.subscribe(
      operation,
      variables: variables,
      context: context,
    );
  }
}
