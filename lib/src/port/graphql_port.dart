import 'package:zuraffa_core/zuraffa_core.dart';

import '../operation/graphql_operation.dart';
import '../wire/graphql_response.dart';

/// The GraphQL capability port.
///
/// A port is the seam an application depends on instead of the transport:
/// every method takes the trailing [ZfaContext] of the v8 contract and answers
/// `Result<GraphqlResponseEnvelope<T>, AppFailure>` (or a stream that carries
/// the same values). No third-party GraphQL vocabulary crosses it.
abstract interface class GraphqlPort {
  /// Runs [operation] as a query or mutation.
  ///
  /// [variables] are encoded by the operation; the returned envelope carries
  /// the decoded data plus the server errors (a GraphQL partial answer keeps
  /// both), the response headers and the status code.
  Future<Result<GraphqlResponseEnvelope<TData>, AppFailure>>
  execute<TVariables, TData>(
    GraphqlOperation<TVariables, TData> operation, {
    TVariables? variables,
    required ZfaContext context,
  });

  /// Runs [operation] as a subscription, emitting one decoded envelope per
  /// server event.
  Stream<Result<GraphqlResponseEnvelope<TData>, AppFailure>>
  subscribe<TVariables, TData>(
    GraphqlOperation<TVariables, TData> operation, {
    TVariables? variables,
    required ZfaContext context,
  });
}
