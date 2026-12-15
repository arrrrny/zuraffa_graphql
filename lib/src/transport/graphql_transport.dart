import 'package:zuraffa_core/zuraffa_core.dart';

import '../wire/graphql_request.dart';
import '../wire/graphql_response.dart';

/// A transport that can carry GraphQL requests.
///
/// The contract is typed-failure-only: every transport failure is an
/// [AppFailure] on the [Result] (or on the stream's error channel), never a
/// raw exception. Implementations own whatever socket or channel they open and
/// release it exactly once from [close].
abstract interface class GraphqlTransport {
  /// Sends a unary [request] (query or mutation).
  Future<Result<GraphqlWireResponse, AppFailure>> send(
    GraphqlRequest request, {
    required ZfaContext context,
  });

  /// Opens a subscription stream for [request].
  ///
  /// Each event is one GraphQL payload. A transport that cannot carry
  /// subscriptions answers a single [Err] naming the limitation.
  Stream<Result<GraphqlWireResponse, AppFailure>> subscribe(
    GraphqlRequest request, {
    required ZfaContext context,
  });

  /// Releases everything this transport owns.
  ///
  /// Idempotent and never throws: a second call is a no-op, and a failure
  /// while closing is swallowed (there is no caller left to report it to).
  Future<void> close();
}
