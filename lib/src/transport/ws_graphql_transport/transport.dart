part of '../ws_graphql_transport.dart';

/// GraphQL over WebSocket, implementing the `graphql-transport-ws` protocol.
///
/// The protocol is a small state machine: the socket opens, the client sends
/// `connection_init` and waits for `connection_ack`, then every operation is
/// an id-tagged `subscribe` whose events are `next` messages until `complete`.
/// `ping` is answered with `pong`. This transport implements that machine,
/// including:
///
/// * unary calls (queries and mutations) over the same socket;
/// * cancellation - a cancelled operation sends `complete` and releases its
///   caller;
/// * reconnect with [ZfaClock] backoff after an unexpected close, re-sending
///   `subscribe` for every still-active subscription;
/// * a clean `onCancel` - closing a subscription stream sends `complete`.
final class WsGraphqlTransport implements GraphqlTransport {
  WsGraphqlTransport({
    required this.endpoint,
    GraphqlWebSocketConnector? connector,
    this.connectionParams = const <String, Object?>{},
    this.connectionParamsProvider,
    this.clock = const ZfaSystemClock(),
    this.reconnectBackoff = const Duration(milliseconds: 200),
    this.maxReconnectAttempts = 5,
    this.ackTimeout = const Duration(seconds: 10),
    this.connectTimeout = const Duration(seconds: 10),
  }) : _connector = connector ?? _defaultConnector;

  /// The `ws(s)://` GraphQL endpoint.
  final Uri endpoint;

  /// Payload sent with `connection_init` (auth tokens, client identity).
  final Map<String, Object?> connectionParams;

  /// Resolves the `connection_init` payload for each (re)connect.
  ///
  /// When set it is awaited every time a handshake starts, so rotated or
  /// refreshed auth credentials reach `connection_init` on a reconnect
  /// instead of replaying the expired [connectionParams] captured at
  /// construction. When it is null [connectionParams] is sent as-is.
  final Future<Map<String, Object?>> Function()? connectionParamsProvider;

  /// Clock the reconnect backoff waits on.
  final ZfaClock clock;

  /// Base delay between reconnect attempts; attempt `n` waits `n * base`.
  final Duration reconnectBackoff;

  /// Reconnect attempts before active subscriptions are failed.
  final int maxReconnectAttempts;

  /// How long a connection may take to answer `connection_ack`.
  final Duration ackTimeout;

  /// How long the TCP/TLS connect (the socket's `ready` future) may take.
  ///
  /// A wall-clock bound like [ackTimeout]: dart:io's static `HttpClient` has no
  /// `connectionTimeout`, so without this a dropped-SYN host holds every caller
  /// for the OS TCP timeout.
  final Duration connectTimeout;

  final GraphqlWebSocketConnector _connector;

  GraphqlWebSocket? _socket;
  // The subscription is cancelled in close() and _disconnect(); the field
  // holds it across those methods, so the linter cannot see the cancel.
  StreamSubscription<Object?>? _socketSubscription;
  Completer<void>? _ack;
  Future<Result<void, AppFailure>>? _connecting;
  bool _acked = false;
  bool _closed = false;
  int _nextId = 0;
  int _reconnectAttempts = 0;
  bool _reconnecting = false;
  final Map<String, _ActiveSubscription> _active =
      <String, _ActiveSubscription>{};
  final Map<String, Completer<Result<GraphqlWireResponse, AppFailure>>> _unary =
      <String, Completer<Result<GraphqlWireResponse, AppFailure>>>{};

  /// Whether [close] has already run.
  bool get isClosed => _closed;

  /// The number of live subscriptions.
  int get activeSubscriptionCount => _active.length;

  @override
  Future<Result<GraphqlWireResponse, AppFailure>> send(
    GraphqlRequest request, {
    required ZfaContext context,
  }) async {
    if (_closed) {
      return Err(
        AppFailure.unexpected(message: 'WsGraphqlTransport is closed'),
      );
    }
    final abort = context.abortFailure;
    if (abort != null) return Err(abort);
    final connected = await _ensureConnected(context);
    if (connected case Err<void, AppFailure>(:final failure)) {
      return Err(failure);
    }

    final id = '${_nextId++}';
    final completer = Completer<Result<GraphqlWireResponse, AppFailure>>();
    _unary[id] = completer;
    final sent = _sendTo(this, <String, Object?>{
      'id': id,
      'type': 'subscribe',
      'payload': request.toWire(),
    });
    if (!sent) {
      // The socket was lost between the connection check and this write, and
      // _handleSocketLoss already cleared _unary: nothing would ever complete
      // the caller, so fail it here instead of stranding it.
      _unary.remove(id);
      return Err(
        AppFailure.network(
          message: 'GraphQL WebSocket lost before the operation was sent',
          reason: NetworkFailureReason.reset,
        ),
      );
    }

    final cancellation = CancellationScope(context);
    Timer? deadlineTimer;
    final deadline = context.deadline;
    if (deadline != null) {
      final remaining = deadline.difference(context.clock.now);
      deadlineTimer = context.clock.createTimer(
        remaining.isNegative ? Duration.zero : remaining,
        () {
          if (!completer.isCompleted) {
            completer.complete(
              Err(AppFailure.timeout(message: 'Deadline exceeded')),
            );
          }
        },
      );
    }

    final Result<GraphqlWireResponse, AppFailure> result;
    try {
      result = await Future.any<Result<GraphqlWireResponse, AppFailure>>([
        completer.future,
        cancellation.signal.then(
          (_) => Err<GraphqlWireResponse, AppFailure>(
            // The signal only fires when the context's token is cancelled, so
            // an abort failure always exists here.
            context.abortFailure!,
          ),
        ),
      ]);
    } finally {
      deadlineTimer?.cancel();
      cancellation.dispose();
    }
    if (_unary.remove(id) != null) {
      _sendTo(this, <String, Object?>{'id': id, 'type': 'complete'});
    }
    return result;
  }

  @override
  Stream<Result<GraphqlWireResponse, AppFailure>> subscribe(
    GraphqlRequest request, {
    required ZfaContext context,
  }) {
    late final StreamController<Result<GraphqlWireResponse, AppFailure>>
    controller;
    String? id;
    Timer? deadlineTimer;
    CancellationScope? cancellation;
    var cancelled = false;

    void release() {
      deadlineTimer?.cancel();
      deadlineTimer = null;
      cancellation?.dispose();
      cancellation = null;
    }

    void fail(AppFailure failure) {
      if (cancelled || controller.isClosed) {
        release();
        return;
      }
      release();
      final activeId = id;
      if (activeId != null && _active.remove(activeId) != null) {
        _sendTo(this, <String, Object?>{'id': activeId, 'type': 'complete'});
      }
      controller.add(Err(failure));
      unawaited(controller.close());
    }

    controller = StreamController<Result<GraphqlWireResponse, AppFailure>>(
      onListen: () async {
        if (_closed) {
          fail(AppFailure.unexpected(message: 'WsGraphqlTransport is closed'));
          return;
        }
        final abort = context.abortFailure;
        if (abort != null) {
          fail(abort);
          return;
        }
        final connected = await _ensureConnected(context);
        // The listener may cancel while the handshake is in flight; the
        // continuation must not register an entry (or send anything) for a
        // stream nobody listens to anymore.
        if (cancelled) {
          unawaited(controller.close());
          return;
        }
        if (connected case Err<void, AppFailure>(:final failure)) {
          fail(failure);
          return;
        }
        if (_closed) {
          fail(AppFailure.unexpected(message: 'WsGraphqlTransport is closed'));
          return;
        }
        // The context may have aborted while the handshake was in flight; do
        // not register an entry or send a frame for an operation nobody owns.
        final abortAfterConnect = context.abortFailure;
        if (abortAfterConnect != null) {
          fail(abortAfterConnect);
          return;
        }
        id = '${_nextId++}';
        final sent = _sendTo(this, <String, Object?>{
          'id': id,
          'type': 'subscribe',
          'payload': request.toWire(),
        });
        if (!sent) {
          // The socket was lost between the connection check and this write,
          // and nothing would ever be delivered. Do not register an active
          // entry for a subscription that was never sent; fail the stream
          // instead of leaving it open with a stale entry.
          fail(
            AppFailure.network(
              message:
                  'GraphQL WebSocket lost before the subscription was sent',
              reason: NetworkFailureReason.reset,
            ),
          );
          return;
        }
        _active[id!] = _ActiveSubscription(
          id: id!,
          request: request,
          context: context,
          controller: controller,
        );
        // A live subscription observes its context for its whole life: a
        // cancel or an elapsed deadline after the handshake still ends it.
        // The scope is released with the subscription (see [release]).
        final scope = CancellationScope(context);
        cancellation = scope;
        unawaited(scope.signal.then((_) => fail(context.abortFailure!)));
        final deadline = context.deadline;
        if (deadline != null) {
          final remaining = deadline.difference(context.clock.now);
          deadlineTimer = context.clock.createTimer(
            remaining.isNegative ? Duration.zero : remaining,
            () => fail(AppFailure.timeout(message: 'Deadline exceeded')),
          );
        }
      },
      onCancel: () {
        cancelled = true;
        release();
        final activeId = id;
        if (activeId == null) return;
        if (_active.remove(activeId) != null) {
          _sendTo(this, <String, Object?>{'id': activeId, 'type': 'complete'});
        }
      },
    );
    return controller.stream;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final active = _active.values.toList(growable: false);
    _active.clear();
    for (final subscription in active) {
      unawaited(subscription.controller.close());
    }
    final pending = _unary.values.toList(growable: false);
    _unary.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.complete(
          Err(AppFailure.cancelled(message: 'WsGraphqlTransport closed')),
        );
      }
    }
    final ack = _ack;
    _ack = null;
    if (ack != null && !ack.isCompleted) {
      ack.completeError(
        AppFailure.cancelled(message: 'WsGraphqlTransport closed'),
      );
    }
    await _socketSubscription?.cancel();
    _socketSubscription = null;
    final socket = _socket;
    _socket = null;
    await socket?.close();
  }

  Future<Result<void, AppFailure>> _ensureConnected(ZfaContext context) {
    if (_acked && _socket != null) {
      return Future<Result<void, AppFailure>>.value(
        const Ok<void, AppFailure>(null),
      );
    }
    final pending = _connecting;
    if (pending != null) return pending;
    final future = _connect(context);
    _connecting = future;
    return future.whenComplete(() => _connecting = null);
  }

  Future<Result<void, AppFailure>> _connect(ZfaContext context) async {
    final abort = context.abortFailure;
    if (abort != null) return Err(abort);
    // The connect phase (the `socket.ready` wait) is fenced by connectTimeout,
    // the context deadline and cancellation: a black-holed endpoint must not
    // hold _connecting - and every concurrent caller - for the OS TCP timeout.
    final contextTimeout = Completer<Object?>();
    final readyCancellation = CancellationScope(context);
    final readyTimeout = Completer<Object?>();
    final readyTimer = Timer(connectTimeout, () {
      if (!readyTimeout.isCompleted) {
        readyTimeout.complete(
          AppFailure.timeout(message: 'GraphQL WebSocket connect timed out'),
        );
      }
    });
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
      final Object? readyOutcome;
      try {
        readyOutcome = await Future.any<Object?>([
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

  void _handleMessage(Object? raw) {
    if (raw is! String) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return;
    }
    if (decoded is! Map) return;
    final message = decoded.map(
      (key, value) => MapEntry(key.toString(), value),
    );
    final type = message['type'];
    final rawId = message['id'];
    final id = rawId?.toString();
    switch (type) {
      case 'connection_ack':
        _acked = true;
        final ack = _ack;
        _ack = null;
        if (ack != null && !ack.isCompleted) ack.complete();
      case 'ping':
        _sendTo(this, <String, Object?>{'type': 'pong'});
      case 'pong':
        break;
      case 'connection_error':
        final ack = _ack;
        _ack = null;
        if (ack != null && !ack.isCompleted) {
          ack.completeError(
            GraphqlFailureMapper.fromGraphqlErrors(
              _errorsOf(message['payload']),
            ),
          );
        }
      case 'next':
        if (id == null) return;
        final wire = _wireOf(message['payload']);
        if (wire case Err<GraphqlWireResponse, AppFailure>(:final failure)) {
          _failOperation(_unary, _active, id, failure);
          return;
        }
        final response = (wire as Ok<GraphqlWireResponse, AppFailure>).value;
        final unary = _unary.remove(id);
        if (unary != null) {
          if (!unary.isCompleted) unary.complete(Ok(response));
          return;
        }
        _active[id]?.controller.add(Ok(response));
      case 'error':
        if (id == null) return;
        _failOperation(
          _unary,
          _active,
          id,
          GraphqlFailureMapper.fromGraphqlErrors(_errorsOf(message['payload'])),
        );
      case 'complete':
        if (id == null) return;
        final unary = _unary.remove(id);
        if (unary != null && !unary.isCompleted) {
          unary.complete(
            Err(
              AppFailure.unexpected(
                message: 'GraphQL operation completed without a data payload',
              ),
            ),
          );
        }
        final active = _active.remove(id);
        if (active != null) unawaited(active.controller.close());
    }
  }

  void _handleSocketLoss(AppFailure failure) {
    _socket = null;
    _socketSubscription = null;
    _acked = false;
    final ack = _ack;
    _ack = null;
    if (ack != null && !ack.isCompleted) ack.completeError(failure);
    final pending = _unary.values.toList(growable: false);
    _unary.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) completer.complete(Err(failure));
    }
    if (_closed || _active.isEmpty) return;
    unawaited(_reconnect());
  }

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
    }
  }

  Future<void> _disconnect() async {
    await _socketSubscription?.cancel();
    _socketSubscription = null;
    final socket = _socket;
    _socket = null;
    _acked = false;
    try {
      await socket?.close();
    } on Exception {
      // Teardown is not a decision: a socket already gone is still released.
    } on Error {
      // Teardown is not a decision: a socket already gone is still released.
    } on AppFailure {
      // Teardown is not a decision: a socket already gone is still released.
    }
  }
}

/// The marker a successful WebSocket connect (the `socket.ready` wait) completes
/// the ready race with.
final class _Ready {
  const _Ready();
}
