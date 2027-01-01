part of '../ws_graphql_transport.dart';

/// The marker a successful WebSocket connect (the `socket.ready` wait) completes
/// the ready race with.
final class _Ready {
  const _Ready();
}

/// Fences the `socket.ready` wait with [connectTimeout], the context deadline
/// ([contextTimeout]) and cancellation: a black-holed endpoint must not hold
/// `_connecting` — and every concurrent caller — for the OS TCP timeout.
/// Returns the ready outcome: a [_Ready] marker on success, or the AppFailure
/// that ended the race (connect timeout, context deadline or cancellation),
/// in which case the caller disconnects and returns the error.
Future<Object?> _fenceReady(
  GraphqlWebSocket socket,
  ZfaContext context,
  Completer<Object?> contextTimeout,
  Duration connectTimeout,
) async {
  final readyCancellation = CancellationScope(context);
  final readyTimeout = Completer<Object?>();
  final readyTimer = Timer(connectTimeout, () {
    if (!readyTimeout.isCompleted) {
      readyTimeout.complete(
        AppFailure.timeout(message: 'GraphQL WebSocket connect timed out'),
      );
    }
  });
  try {
    return await Future.any<Object?>([
      socket.ready.then<Object?>((_) => const _Ready()),
      // The signal only fires when the token is cancelled, so an abort
      // failure always exists here.
      readyCancellation.signal.then<Object?>((_) => context.abortFailure!),
      readyTimeout.future,
      contextTimeout.future,
    ]);
  } finally {
    readyTimer.cancel();
    readyCancellation.dispose();
  }
}
