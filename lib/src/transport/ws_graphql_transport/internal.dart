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

///
/// The reconnect loop: after a socket loss, re-establish the connection
/// and re-subscribe every still-active subscription under the attempt
/// budget. Kept out of the class body to respect the 600-LOC file ceiling;
/// members stay library-private (same library, so private fields and
/// methods remain reachable).
///
extension _WsGraphqlTransportReconnect on WsGraphqlTransport {
  Future<void> _reconnect() async {
    // Socket loss while a reconnect attempt is in flight must join the running
    // loop, not start a parallel one: two loops race on _reconnectAttempts,
    // _socket and _connecting and exhaust the attempt budget twice as fast.
    // A loss arriving while this loop is still finishing its send round is
    // observed by that loop after the sends (`_socket` is already null), so it
    // re-enters on its own: joining it here is enough.
    if (_reconnecting) return;
    _reconnecting = true;
    try {
      while (!_closed &&
          _active.isNotEmpty &&
          _reconnectAttempts < maxReconnectAttempts) {
        _reconnectAttempts++;
        await clock.sleep(reconnectBackoff * _reconnectAttempts);
        if (_closed || _active.isEmpty) return;
        final context = _active.values.first.context;
        final connected = await _ensureConnected(context);
        if (connected.isOk) {
          var allResent = true;
          for (final active in _active.values) {
            if (!_sendTo(this, <String, Object?>{
              'id': active.id,
              'type': 'subscribe',
              'payload': active.request.toWire(),
            })) {
              allResent = false;
              break;
            }
          }
          if (allResent && _socket != null) {
            // Only a completed re-subscribe on a live socket resets the
            // budget. Resetting on the handshake alone lets a socket that
            // dies during the send round loop forever: every round "succeeds"
            // and the attempt cap never grows.
            _reconnectAttempts = 0;
            return;
          }
          // At least one re-subscribe frame was not written (or the socket
          // died mid-round): looping again keeps the active subscriptions
          // alive without refilling the attempt budget.
          continue;
        }
        // The first context can be done (cancelled, expired) while its
        // siblings are still live: fail ONLY those, and let the next round
        // reconnect the live ones. A shared reconnect never poisons them.
        _failAbortedActive(_active);
      }
      if (_active.isEmpty) return;
      _failActive(
        _active,
        AppFailure.network(
          message: 'GraphQL WebSocket reconnect attempts exhausted',
          reason: NetworkFailureReason.reset,
        ),
      );
    } finally {
      _reconnecting = false;
      // The episode ended for any reason - exhausted budget, _closed, or no
      // active subscription - so the NEXT episode starts from a full budget.
      // Without this reset the counter would stay at maxReconnectAttempts and
      // a later subscription on the still-open transport could never
      // reconnect: its first socket loss would fail it immediately.
      _reconnectAttempts = 0;
    }
  }
}
