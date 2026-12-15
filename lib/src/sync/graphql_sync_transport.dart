import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'package:zuraffa_core/zuraffa_core.dart';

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
/// A server that no longer holds the cursor answers a
/// [SyncCursorRejectedFailure] from the operation's decode; the worker then
/// clears its cursor and does one full pull, which is why this adapter never
/// retries a delta that cannot resolve.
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
    return result.map((_) {});
  }
}
