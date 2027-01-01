part of '../ws_graphql_transport.dart';

extension _WsGraphqlTransportConnect on WsGraphqlTransport {
  Future<Result<void, AppFailure>> _ensureConnected(ZfaContext context) async {
    if (_acked && _socket != null) {
      return const Ok<void, AppFailure>(null);
    }
    final pending = _connecting;
    final owner = _connectingContext;
    if (pending != null) {
      final joined = await pending;
      return _forJoiner(joined, context, owner);
    }
    final future = _connect(context);
    _connectingContext = context;
    _connecting = future;
    try {
      return await future;
    } finally {
      if (identical(_connecting, future)) {
        _connecting = null;
        _connectingContext = null;
      }
    }
  }

  /// A joiner never inherits the connect context's abort: when the shared
  /// handshake failed because the owner context was done and this caller is
  /// still live, the joiner answers a retryable reset so its own retry policy
  /// can recover instead of failing an operation it never made.
  Result<void, AppFailure> _forJoiner(
    Result<void, AppFailure> joined,
    ZfaContext context,
    ZfaContext? owner,
  ) {
    if (joined.isOk) return joined;
    // The joiner cancelled itself: its own abort wins over the shared one.
    final joinerAbort = context.abortFailure;
    if (joinerAbort != null) return Err(joinerAbort);
    // The owner is still live, so this is not an owner abort: report the
    // failure unchanged (a non-abort connect failure, a socket loss, ...).
    final ownerAbort = owner?.abortFailure;
    if (ownerAbort == null) return joined;
    // The handshake died because the owner was cancelled or timed out: a live
    // joiner must not inherit that abort, so it gets a retryable reset.
    return Err(
      AppFailure.network(
        message: 'GraphQL WebSocket handshake was aborted by another request',
        reason: NetworkFailureReason.reset,
      ),
    );
  }

  Future<Result<void, AppFailure>> _connect(ZfaContext context) async {
    final abort = context.abortFailure;
    if (abort != null) return Err(abort);
    final contextTimeout = Completer<Object?>();
    Timer? contextTimer;
    try {
      final socket = _connector(endpoint);
      _socket = socket;
      _acked = false;
      _socketSubscription = socket.messages.listen(
        _handleMessage,
        onError: (Object error, StackTrace stackTrace) => _handleSocketLoss(
          GraphqlFailureMapper.fromException(error, stackTrace),
        ),
        onDone: () => _handleSocketLoss(
          AppFailure.network(
            message: 'GraphQL WebSocket closed',
            reason: NetworkFailureReason.reset,
          ),
        ),
        cancelOnError: true,
      );
      final deadline = context.deadline;
      if (deadline != null) {
        final remaining = deadline.difference(context.clock.now);
        contextTimer = context.clock.createTimer(
          remaining.isNegative ? Duration.zero : remaining,
          () {
            if (!contextTimeout.isCompleted) {
              contextTimeout.complete(
                AppFailure.timeout(
                  message: 'GraphQL WebSocket handshake timed out',
                ),
              );
            }
          },
        );
      }
      final readyOutcome = await _fenceReady(
        socket,
        context,
        contextTimeout,
        connectTimeout,
      );
      if (readyOutcome is AppFailure) {
        await _disconnect();
        return Err(readyOutcome);
      }

      // Resolve the init payload before arming the ack race: a provider that
      // throws must not leave a pending ack behind, and a rotated credential
      // is exactly what a reconnect needs to send. The provider is user code,
      // so it gets the same fence as the ack race below: a hung future must
      // not wedge _connecting past close(), and cancellation, timeout or a
      // socket loss during it must answer promptly instead of after a doomed
      // connection_init.
      final provider = connectionParamsProvider;
      final Map<String, Object?> params;
      if (provider == null) {
        params = connectionParams;
      } else {
        final providerCancellation = CancellationScope(context);
        final providerTimeout = Completer<Object?>();
        final providerTimer = Timer(ackTimeout, () {
          if (!providerTimeout.isCompleted) {
            providerTimeout.complete(
              AppFailure.timeout(
                message: 'GraphQL connection params timed out',
              ),
            );
          }
        });
        final Object? resolved;
        try {
          resolved = await Future.any<Object?>([
            provider(),
            // The signal only fires when the token is cancelled, so an abort
            // failure always exists here.
            providerCancellation.signal.then<Object?>(
              (_) => context.abortFailure!,
            ),
            providerTimeout.future,
            contextTimeout.future,
          ]);
        } finally {
          providerTimer.cancel();
          providerCancellation.dispose();
        }
        if (resolved is AppFailure) {
          await _disconnect();
          return Err(resolved);
        }
        params = resolved as Map<String, Object?>;
        if (!identical(_socket, socket)) {
          return Err(
            AppFailure.network(
              message: 'GraphQL WebSocket lost during connection init',
            ),
          );
        }
      }

      final ack = Completer<void>();
      _ack = ack;
      _sendTo(this, <String, Object?>{
        'type': 'connection_init',
        'payload': params,
      });

      final ackCancellation = CancellationScope(context);
      final timeout = Completer<Object?>();
      final timer = Timer(ackTimeout, () {
        if (!timeout.isCompleted) {
          timeout.complete(
            AppFailure.timeout(
              message: 'GraphQL WebSocket connection_ack timed out',
            ),
          );
        }
      });
      final Object? outcome;
      try {
        outcome = await Future.any<Object?>([
          ack.future.then<Object?>((_) => const _Acked()),
          // The signal only fires when the token is cancelled, so an abort
          // failure always exists here.
          ackCancellation.signal.then<Object?>((_) => context.abortFailure!),
          timeout.future,
          contextTimeout.future,
        ]);
      } finally {
        timer.cancel();
        ackCancellation.dispose();
      }
      if (outcome is AppFailure) {
        _ack = null;
        await _disconnect();
        return Err(outcome);
      }
      _acked = true;
      // The attempt budget is NOT reset here: _connect also runs from inside
      // the reconnect loop (_ensureConnected), and a server that acks then
      // immediately drops the socket would reset the cap every round. Only a
      // completed re-subscribe on a live socket resets it (see _reconnect).
      return const Ok<void, AppFailure>(null);
    } on Exception catch (error, stackTrace) {
      await _disconnect();
      return Err(GraphqlFailureMapper.fromException(error, stackTrace));
    } on Error catch (error, stackTrace) {
      await _disconnect();
      return Err(GraphqlFailureMapper.fromException(error, stackTrace));
    } on AppFailure catch (error, stackTrace) {
      await _disconnect();
      return Err(GraphqlFailureMapper.fromException(error, stackTrace));
    } finally {
      contextTimer?.cancel();
    }
  }
}
