part of '../ws_graphql_transport.dart';

/// Sends [message] over [transport], reporting whether it reached the socket.
///
/// A `false` answer means the message was NOT written: the transport is
/// closed, the socket is already gone, the sink closed underneath the write,
/// or the message could not be JSON-encoded. Callers that own a pending
/// completer must settle it themselves.
bool _sendTo(WsGraphqlTransport transport, Map<String, Object?> message) {
  final socket = transport._socket;
  if (transport._closed || socket == null) return false;
  try {
    socket.send(jsonEncode(message));
    return true;
  } on Object {
    // A non-JSON-encodable payload throws an [Error] (not an [Exception]) and
    // a socket can be gone underneath the state check; either way the message
    // did not go out. The socket loss handler already owns the pending state.
    return false;
  }
}

void _failOperation(
  Map<String, Completer<Result<GraphqlWireResponse, AppFailure>>> unary,
  Map<String, _ActiveSubscription> active,
  String id,
  AppFailure failure,
) {
  final pendingUnary = unary.remove(id);
  if (pendingUnary != null && !pendingUnary.isCompleted) {
    pendingUnary.complete(Err(failure));
    return;
  }
  final pendingActive = active.remove(id);
  if (pendingActive != null) {
    pendingActive.controller.add(Err(failure));
    unawaited(pendingActive.controller.close());
  }
}

/// Settles each active subscription whose own context is done, with that
/// context's abort failure.
///
/// The reconnect handshake is shared by every active subscription, but a
/// cancelled token or an elapsed deadline is a decision about ONE of them:
/// failing all siblings because the first context is done is how a healthy
/// subscription used to die.
void _failAbortedActive(Map<String, _ActiveSubscription> active) {
  for (final subscription in active.values.toList(growable: false)) {
    final failure = subscription.context.abortFailure;
    if (failure == null) continue;
    if (active.remove(subscription.id) == null) continue;
    subscription.controller.add(Err(failure));
    unawaited(subscription.controller.close());
  }
}

/// Settles every active subscription with [failure].
void _failActive(Map<String, _ActiveSubscription> active, AppFailure failure) {
  final subscriptions = active.values.toList(growable: false);
  active.clear();
  for (final subscription in subscriptions) {
    subscription.controller.add(Err(failure));
    unawaited(subscription.controller.close());
  }
}

/// The marker a successful `connection_ack` race completes with.
final class _Acked {
  const _Acked();
}

final class _ActiveSubscription {
  _ActiveSubscription({
    required this.id,
    required this.request,
    required this.context,
    required this.controller,
  });

  final String id;
  final GraphqlRequest request;
  final ZfaContext context;
  final StreamController<Result<GraphqlWireResponse, AppFailure>> controller;
}
