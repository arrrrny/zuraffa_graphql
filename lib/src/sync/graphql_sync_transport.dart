import 'package:zuraffa_core/zuraffa_core.dart';

import '../failure/graphql_failure_mapper.dart';
import '../operation/graphql_operation.dart';
import '../port/graphql_port.dart';

/// The variables a push sends: the merged patch per entity key, and the
/// idempotency key naming the batch.
final class GraphqlSyncPushVariables<T extends ZorphyEntityBase<K>, K> {
  const GraphqlSyncPushVariables({
    required this.patches,
    required this.idempotencyKey,
  });

  /// The merged patches, keyed by entity identity.
  final Map<K, ZorphyPatch<T>> patches;

  /// The batch identity a retry re-sends unchanged.
  final String idempotencyKey;
}

/// The [ZfaSyncTransport] over a pair of GraphQL operations.
///
/// Both operations are supplied fully typed by the caller - typically code
/// generated in Layer 2 - so this adapter carries no entity-specific wire
/// knowledge: [pull] decodes the server's patches into a [ZfaSyncPull] at the
/// boundary, and [push] encodes the merged patch map. That is the same
/// division of labor the kernel states for `ZfaSyncTransport`: the interface
/// ships in the kernel, the transport is provided by the layer that may import
/// an HTTP client.
///
/// A server that no longer holds the cursor answers a GraphQL error with
/// `extensions.code == 'SYNC_CURSOR_REJECTED'`; [GraphqlFailureMapper] maps
/// that code to a non-retryable [SyncCursorRejectedFailure]. A response that
/// carries `errors` alongside its data - partial or error-only - is surfaced
/// as an [Err] here too, so the worker never retires outbox entries on a
/// partial answer; a partial pull also advances the cursor past the errored
/// patches, and returning [Err] keeps them due on the next pull. The worker
/// then clears its cursor and does one full pull, which is why this adapter
/// never retries a delta that cannot resolve.
final class GraphqlSyncTransport<T extends ZorphyEntityBase<K>, K>
    implements ZfaSyncTransport<T, K> {
  const GraphqlSyncTransport({
    required this.port,
    required this.context,
    required this.pullOperation,
    required this.pushOperation,
  });

  /// The GraphQL port both operations run through.
  final GraphqlPort port;

  /// The context (tracing, cancellation, deadline) of one sync round.
  final ZfaContext Function() context;

  /// Pulls remote patches since a cursor; `null` asks for the full state.
  final GraphqlOperation<String?, ZfaSyncPull<T, K>> pullOperation;

  /// Pushes one merged batch under an idempotency key.
  final GraphqlOperation<GraphqlSyncPushVariables<T, K>, void> pushOperation;

  @override
  Future<Result<ZfaSyncPull<T, K>, AppFailure>> remotePatches({
    String? cursor,
  }) async {
    final result = await port.execute(
      pullOperation,
      variables: cursor,
      context: context(),
    );
    return result.flatMap((envelope) {
      if (envelope.hasErrors) {
        return Err(
          GraphqlFailureMapper.fromGraphqlErrors(
            envelope.errors,
            statusCode: envelope.statusCode,
            headers: envelope.headers,
          ),
        );
      }
      final data = envelope.data;
      if (data == null) {
        return Err(
          AppFailure.unexpected(
            message: 'GraphQL sync pull answered no data payload',
          ),
        );
      }
      return Ok(data);
    });
  }

  @override
  Future<Result<void, AppFailure>> push(
    Map<K, ZorphyPatch<T>> patches, {
    required String idempotencyKey,
  }) async {
    final result = await port.execute(
      pushOperation,
      variables: GraphqlSyncPushVariables<T, K>(
        patches: patches,
        idempotencyKey: idempotencyKey,
      ),
      context: context(),
    );
    return result.flatMap((envelope) {
      if (envelope.hasErrors) {
        return Err(
          GraphqlFailureMapper.fromGraphqlErrors(
            envelope.errors,
            statusCode: envelope.statusCode,
            headers: envelope.headers,
          ),
        );
      }
      return const Ok<void, AppFailure>(null);
    });
  }
}
