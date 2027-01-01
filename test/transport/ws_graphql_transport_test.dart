import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:zuraffa_core/zuraffa_core.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

final Uri _endpoint = Uri.parse('wss://api.example.com/graphql');

final class FakeGraphqlSocket implements GraphqlWebSocket {
  FakeGraphqlSocket({Future<void>? ready, bool sync = false})
    : _ready = ready ?? Future<void>.value(),
      _messages = StreamController<Object?>(sync: sync);

  final Future<void> _ready;
  final StreamController<Object?> _messages;
  final List<Object?> sent = <Object?>[];
  int closeCount = 0;
  bool throwOnSend = false;
  Object? closeError;

  @override
  Future<void> get ready => _ready;

  @override
  Stream<Object?> get messages => _messages.stream;

  @override
  void send(Object? message) {
    if (throwOnSend) throw StateError('sink closed');
    sent.add(message);
  }

  @override
  Future<void> close() async {
    closeCount++;
    if (closeError != null) throw closeError!;
    if (!_messages.isClosed) await _messages.close();
  }

  void emit(Object? message) {
    if (!_messages.isClosed) _messages.add(message);
  }

  void emitError(Object error) {
    if (!_messages.isClosed) _messages.addError(error);
  }

  Future<void> finish() => _messages.close();

  List<Map<String, Object?>> get sentJson => sent
      .map(
        (message) =>
            (jsonDecode(message! as String) as Map).cast<String, Object?>(),
      )
      .toList();

  List<Map<String, Object?>> ofType(String type) =>
      sentJson.where((message) => message['type'] == type).toList();
}

/// A [FakeGraphqlSocket] that records every send ATTEMPT (including the ones
/// [throwOnSend] rejects) so a test can count reconnect resend rounds — a
/// rejected write never reaches [FakeGraphqlSocket.sent].
final class RecordingSocket extends FakeGraphqlSocket {
  final List<String> attemptedTypes = <String>[];

  @override
  void send(Object? message) {
    final decoded = jsonDecode(message! as String) as Map;
    attemptedTypes.add(decoded['type']! as String);
    super.send(message);
  }
}

Future<void> settle() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('WsGraphqlTransport unary', () {
    test('runs the connection handshake then the operation', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
        connectionParams: <String, Object?>{'token': 'abc'},
      );
      final future = transport.send(
        const GraphqlRequest(
          document: 'query { x }',
          variables: <String, Object?>{'id': 1},
        ),
        context: ZfaContext.root(),
      );
      await settle();
      final init = socket.ofType('connection_init').single;
      expect(init['payload'], <String, Object?>{'token': 'abc'});

      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      final subscribe = socket.ofType('subscribe').single;
      expect(subscribe['payload'], <String, Object?>{
        'query': 'query { x }',
        'variables': <String, Object?>{'id': 1},
        // The generated wire codec always writes the extensions map.
        'extensions': <String, Object?>{},
      });
      final id = subscribe['id'];

      socket.emit(
        jsonEncode(<String, Object?>{
          'id': id,
          'type': 'next',
          'payload': <String, Object?>{
            'data': <String, Object?>{'x': 1},
          },
        }),
      );
      final result = await future;
      expect(result.valueOrNull!.data, <String, Object?>{'x': 1});
      await transport.close();
    });

    test(
      'a call during the handshake joins it instead of racing the ack',
      () async {
        final socket = FakeGraphqlSocket();
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) => socket,
        );
        final first = transport.send(
          const GraphqlRequest(document: 'query { a }'),
          context: ZfaContext.root(),
        );
        await settle();
        // The socket exists but is not acked yet: the fast path must require
        // BOTH operands, so this call waits on the in-flight handshake.
        final second = transport.send(
          const GraphqlRequest(document: 'query { b }'),
          context: ZfaContext.root(),
        );
        await settle();
        expect(socket.ofType('subscribe'), isEmpty);
        socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
        await settle();
        final ids = socket
            .ofType('subscribe')
            .map((message) => message['id'])
            .toList();
        expect(ids, hasLength(2));
        for (final id in ids) {
          socket.emit(
            jsonEncode(<String, Object?>{
              'id': id,
              'type': 'next',
              'payload': <String, Object?>{'data': <String, Object?>{}},
            }),
          );
        }
        expect((await first).isOk, isTrue);
        expect((await second).isOk, isTrue);
        await transport.close();
      },
    );

    test('answers ping with pong', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'ping'}));
      await settle();
      expect(socket.ofType('pong'), hasLength(1));
      socket.emit(jsonEncode(<String, Object?>{'type': 'pong'}));
      socket.emit(
        jsonEncode(<String, Object?>{
          'id': socket.ofType('subscribe').single['id'],
          'type': 'next',
          'payload': <String, Object?>{'data': <String, Object?>{}},
        }),
      );
      expect((await future).isOk, isTrue);
      await transport.close();
    });

    test('a pong before the ack is ignored', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      // `pong` is a no-op: it must never fall through into the
      // connection_error handling while the ack is still pending.
      socket.emit(jsonEncode(<String, Object?>{'type': 'pong'}));
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      expect(socket.ofType('subscribe'), hasLength(1));
      socket.emit(
        jsonEncode(<String, Object?>{
          'id': socket.ofType('subscribe').single['id'],
          'type': 'next',
          'payload': <String, Object?>{'data': <String, Object?>{}},
        }),
      );
      expect((await future).isOk, isTrue);
      await transport.close();
    });

    test('a connection_error fails the call', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      socket.emit(
        jsonEncode(<String, Object?>{
          'type': 'connection_error',
          'payload': <Object?>[
            <String, Object?>{
              'message': 'denied',
              'extensions': <String, Object?>{'code': 'FORBIDDEN'},
            },
          ],
        }),
      );
      expect((await future).errorOrNull, isA<PolicyDeniedFailure>());
      await transport.close();
    });

    test('an ack timeout is a TimeoutFailure', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
        ackTimeout: const Duration(milliseconds: 20),
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isA<TimeoutFailure>());
      expect(socket.closeCount, greaterThanOrEqualTo(1));
      await transport.close();
    });

    test('a cancelled context stops the handshake', () async {
      final socket = FakeGraphqlSocket();
      final token = CancellationToken();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(cancellation: token),
      );
      await settle();
      token.cancel('operator');
      expect((await future).errorOrNull, isA<CancelledFailure>());
      await transport.close();
    });

    test(
      'a joiner never receives the connect context\'s cancellation',
      () async {
        final socket = FakeGraphqlSocket();
        final ownerToken = CancellationToken();
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) => socket,
        );
        final owner = transport.send(
          const GraphqlRequest(document: 'query { a }'),
          context: ZfaContext.root(cancellation: ownerToken),
        );
        await settle();
        // A second caller joins the in-flight handshake with a live context.
        final joiner = transport.send(
          const GraphqlRequest(document: 'query { b }'),
          context: ZfaContext.root(),
        );
        await settle();
        ownerToken.cancel('operator');
        // The owner gets its own abort; the joiner gets a retryable reset, not
        // the owner's cancellation, so its own retry policy can recover.
        expect((await owner).errorOrNull, isA<CancelledFailure>());
        final joinerFailure = (await joiner).errorOrNull!;
        expect(joinerFailure, isA<NetworkFailure>());
        expect(
          (joinerFailure as NetworkFailure).reason,
          NetworkFailureReason.reset,
        );
        expect(joinerFailure.isRetryable, isTrue);
        expect(socket.closeCount, greaterThanOrEqualTo(1));
        await transport.close();
      },
    );

    test(
      'the owner still receives its own abort when a joiner joins',
      () async {
        final socket = FakeGraphqlSocket();
        final ownerToken = CancellationToken();
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) => socket,
        );
        final owner = transport.send(
          const GraphqlRequest(document: 'query { a }'),
          context: ZfaContext.root(cancellation: ownerToken),
        );
        await settle();
        final joiner = transport.send(
          const GraphqlRequest(document: 'query { b }'),
          context: ZfaContext.root(),
        );
        await settle();
        ownerToken.cancel('operator');
        // The owner path is untouched: it keeps its own cancellation even with
        // a live joiner on the same shared handshake.
        expect((await owner).errorOrNull, isA<CancelledFailure>());
        expect((await joiner).errorOrNull, isA<NetworkFailure>());
        await transport.close();
      },
    );

    test(
      'a joiner whose own context is also cancelled receives its own abort',
      () async {
        final socket = FakeGraphqlSocket();
        final ownerToken = CancellationToken();
        final joinerToken = CancellationToken();
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) => socket,
        );
        final owner = transport.send(
          const GraphqlRequest(document: 'query { a }'),
          context: ZfaContext.root(cancellation: ownerToken),
        );
        await settle();
        final joiner = transport.send(
          const GraphqlRequest(document: 'query { b }'),
          context: ZfaContext.root(cancellation: joinerToken),
        );
        await settle();
        ownerToken.cancel('owner-cancel');
        joinerToken.cancel('joiner-cancel');
        expect((await owner).errorOrNull, isA<CancelledFailure>());
        final joinerFailure = (await joiner).errorOrNull!;
        // The joiner's own abort wins over the shared owner abort: the failure
        // is the joiner's, not the owner's cancellation.
        expect(joinerFailure, isA<CancelledFailure>());
        expect(joinerFailure.message, 'joiner-cancel');
        await transport.close();
      },
    );

    test('a failed connect is reported unchanged to every joiner', () async {
      final ready = Completer<void>();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => FakeGraphqlSocket(ready: ready.future),
      );
      final first = transport.send(
        const GraphqlRequest(document: 'query { a }'),
        context: ZfaContext.root(),
      );
      await settle();
      final second = transport.send(
        const GraphqlRequest(document: 'query { b }'),
        context: ZfaContext.root(),
      );
      await settle();
      // The in-flight handshake fails with a non-abort error; it must be
      // reported unchanged to the joiner too (not translated to a reset).
      ready.completeError(StateError('no route'));
      expect((await first).errorOrNull, isA<UnexpectedFailure>());
      expect((await second).errorOrNull, isA<UnexpectedFailure>());
      await transport.close();
    });

    test('an already-cancelled context fails before connecting', () async {
      var connects = 0;
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) {
          connects++;
          return FakeGraphqlSocket();
        },
      );
      final token = CancellationToken()..cancel('operator');
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(cancellation: token),
      );
      expect(result.errorOrNull, isA<CancelledFailure>());
      expect(connects, 0);
      await transport.close();
    });

    test('a failed socket ready is normalized', () async {
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => FakeGraphqlSocket(
          ready: Future<void>.error(StateError('no route')),
        ),
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isA<UnexpectedFailure>());
      await transport.close();
    });

    test(
      'a socket ready failing with a WebSocketChannelException is a retryable '
      'network failure',
      () async {
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) => FakeGraphqlSocket(
            ready: Future<void>.error(
              WebSocketChannelException('handshake failed'),
            ),
          ),
        );
        final result = await transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(),
        );
        final failure = result.errorOrNull!;
        expect(failure, isA<NetworkFailure>());
        expect(failure.isRetryable, isTrue);
        expect((failure as NetworkFailure).reason, NetworkFailureReason.reset);
        await transport.close();
      },
    );

    test('a socket stream error with a WebSocketChannelException fails the '
        'pending call retryably', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      socket.emitError(WebSocketChannelException('reset'));
      final failure = (await future).errorOrNull!;
      expect(failure, isA<NetworkFailure>());
      expect(failure.isRetryable, isTrue);
      expect((failure as NetworkFailure).reason, NetworkFailureReason.reset);
      await transport.close();
    });

    test('an error payload on next is a protocol failure', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      socket.emit(
        jsonEncode(<String, Object?>{
          'id': socket.ofType('subscribe').single['id'],
          'type': 'next',
          'payload': <Object?>[],
        }),
      );
      final failure = (await future).errorOrNull! as NetworkFailure;
      expect(failure.reason, NetworkFailureReason.protocol);
      await transport.close();
    });

    test(
      'a next payload with a mistyped field is a protocol failure',
      () async {
        final socket = FakeGraphqlSocket();
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) => socket,
        );
        final future = transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(),
        );
        await settle();
        socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
        await settle();
        socket.emit(
          jsonEncode(<String, Object?>{
            'id': socket.ofType('subscribe').single['id'],
            'type': 'next',
            'payload': <String, Object?>{'data': <Object?>[], 'unknownKey': 1},
          }),
        );
        final failure = (await future).errorOrNull! as NetworkFailure;
        expect(failure.reason, NetworkFailureReason.protocol);
        expect(failure.message, contains('GraphqlWireResponse'));
        await transport.close();
      },
    );

    test('a next payload with unknown keys still decodes', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      socket.emit(
        jsonEncode(<String, Object?>{
          'id': socket.ofType('subscribe').single['id'],
          'type': 'next',
          'payload': <String, Object?>{
            'data': <String, Object?>{'x': 1},
            'hasNext': true,
          },
        }),
      );
      expect((await future).valueOrNull!.data, <String, Object?>{'x': 1});
      await transport.close();
    });

    test('a malformed error entry in a next payload is kept', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      socket.emit(
        jsonEncode(<String, Object?>{
          'id': socket.ofType('subscribe').single['id'],
          'type': 'next',
          'payload': <String, Object?>{
            'data': <String, Object?>{'x': 1},
            'errors': <Object?>[
              <String, Object?>{'message': 'ok'},
              <String, Object?>{'message': 'bad', 'locations': 'oops'},
              'not-a-map',
            ],
          },
        }),
      );
      final wire = (await future).valueOrNull!;
      expect(wire.data, <String, Object?>{'x': 1});
      expect(wire.errors, hasLength(3));
      expect(wire.errors.first.message, 'ok');
      expect(wire.errors[1].message, contains('Malformed GraphQL error'));
      expect(wire.errors[2].message, contains('Malformed GraphQL error'));
      await transport.close();
    });

    test('a complete without data is a typed failure', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      socket.emit(
        jsonEncode(<String, Object?>{
          'id': socket.ofType('subscribe').single['id'],
          'type': 'complete',
        }),
      );
      expect((await future).errorOrNull, isA<UnexpectedFailure>());
      await transport.close();
    });

    test('an error message terminates the call', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      socket.emit(
        jsonEncode(<String, Object?>{
          'id': socket.ofType('subscribe').single['id'],
          'type': 'error',
          'payload': <Object?>[
            <String, Object?>{
              'message': 'bad',
              'extensions': <String, Object?>{'code': 'NOT_FOUND'},
            },
          ],
        }),
      );
      expect((await future).errorOrNull, isA<NotFoundFailure>());
      await transport.close();
    });

    test('a deadline that elapses in flight fails the call', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(
          deadline: DateTime.now().add(const Duration(milliseconds: 40)),
        ),
      );
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      expect((await future).errorOrNull, isA<TimeoutFailure>());
      await transport.close();
    });

    test(
      'a send fails on the virtual clock while the handshake is pending',
      () async {
        // The context deadline must bound the connect/ack handshake through
        // the clock seam: a virtual advance fires it with no real time, well
        // under the transport's real ackTimeout. Unfixed, the handshake waits
        // out the real ackTimeout and the guard turns this red.
        final contextClock = ZfaVirtualClock(1);
        final socket = FakeGraphqlSocket();
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) => socket,
          ackTimeout: const Duration(seconds: 10),
        );
        final future = transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(
            clock: contextClock,
            deadline: contextClock.now.add(const Duration(seconds: 30)),
          ),
        );
        try {
          await settle();
          // The server never sends connection_ack.
          contextClock.advance(const Duration(seconds: 60));
          final result = await future.timeout(const Duration(seconds: 3));
          expect(result.errorOrNull, isA<TimeoutFailure>());
        } finally {
          await transport.close();
        }
      },
    );

    test('a send fails on a real deadline while the handshake is pending, well under ackTimeout', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
        ackTimeout: const Duration(seconds: 10),
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(
          deadline: DateTime.now().add(const Duration(milliseconds: 30)),
        ),
      );
      try {
        await settle();
        // The server never sends connection_ack: only the context deadline
        // may end the handshake, and it must do so well under the 10s
        // ackTimeout, closing the socket.
        final result = await future.timeout(const Duration(seconds: 3));
        expect(result.errorOrNull, isA<TimeoutFailure>());
        expect(socket.closeCount, 1);
      } finally {
        await transport.close();
      }
    });

    test(
      'a send fails on the virtual clock once the operation is unanswered',
      () async {
        final contextClock = ZfaVirtualClock(1);
        final socket = FakeGraphqlSocket();
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) => socket,
        );
        final future = transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(
            clock: contextClock,
            deadline: contextClock.now.add(const Duration(seconds: 30)),
          ),
        );
        try {
          await settle();
          socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
          await settle();
          // The server acks the handshake but never answers the operation;
          // the context deadline must end the call through the clock seam.
          contextClock.advance(const Duration(seconds: 60));
          final result = await future.timeout(const Duration(seconds: 3));
          expect(result.errorOrNull, isA<TimeoutFailure>());
        } finally {
          await transport.close();
        }
      },
    );

    test('a socket error fails the pending call', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      socket.emitError(StateError('boom'));
      expect((await future).errorOrNull, isA<UnexpectedFailure>());
      await transport.close();
    });

    test('ignores malformed server messages', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      socket.emit(42);
      socket.emit('not json');
      socket.emit('[]');
      socket.emit('{"type": 5}');
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      socket.emit(
        jsonEncode(<String, Object?>{
          'id': socket.ofType('subscribe').single['id'],
          'type': 'next',
          'payload': <String, Object?>{'data': <String, Object?>{}},
        }),
      );
      expect((await future).isOk, isTrue);
      await transport.close();
    });

    test('a closed sink on send is tolerated', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      socket.throwOnSend = true;
      socket.emit(jsonEncode(<String, Object?>{'type': 'ping'}));
      await settle();
      socket.throwOnSend = false;
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      socket.emit(
        jsonEncode(<String, Object?>{
          'id': socket.ofType('subscribe').single['id'],
          'type': 'next',
          'payload': <String, Object?>{'data': <String, Object?>{}},
        }),
      );
      expect((await future).isOk, isTrue);
      await transport.close();
    });

    test(
      'a write that cannot happen fails the call instead of stranding it',
      () async {
        final socket = FakeGraphqlSocket();
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) => socket,
        );
        final warm = transport.send(
          const GraphqlRequest(document: 'query { warm }'),
          context: ZfaContext.root(),
        );
        await settle();
        socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
        await settle();
        socket.emit(
          jsonEncode(<String, Object?>{
            'id': socket.ofType('subscribe').single['id'],
            'type': 'next',
            'payload': <String, Object?>{'data': <String, Object?>{}},
          }),
        );
        expect((await warm).isOk, isTrue);

        socket.throwOnSend = true;
        final stalled = transport.send(
          const GraphqlRequest(document: 'query { lost }'),
          context: ZfaContext.root(),
        );
        expect((await stalled).errorOrNull, isA<NetworkFailure>());
        await transport.close();
      },
    );

    test(
      'a non-json-encodable send fails the call instead of throwing',
      () async {
        final socket = FakeGraphqlSocket();
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) => socket,
        );
        addTearDown(transport.close);
        final warm = transport.send(
          const GraphqlRequest(document: 'query { warm }'),
          context: ZfaContext.root(),
        );
        await settle();
        socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
        await settle();
        socket.emit(
          jsonEncode(<String, Object?>{
            'id': socket.ofType('subscribe').single['id'],
            'type': 'next',
            'payload': <String, Object?>{'data': <String, Object?>{}},
          }),
        );
        expect((await warm).isOk, isTrue);

        // A DateTime variable is not JSON-encodable. The old _sendTo let the
        // JsonUnsupportedObjectError escape, so this future never produced Err.
        final stalled = transport.send(
          GraphqlRequest(
            document: 'query { lost }',
            variables: <String, Object?>{'at': DateTime.now()},
          ),
          context: ZfaContext.root(),
        );
        expect((await stalled).errorOrNull, isA<NetworkFailure>());
        await transport.close();
      },
    );
  });

  group('WsGraphqlTransport subscriptions', () {
    test('streams next events until complete', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final events = <Result<GraphqlWireResponse, AppFailure>>[];
      // ignore: cancel_subscriptions
      final subscription = transport
          .subscribe(
            const GraphqlRequest(
              document: 'subscription { tick }',
              kind: GraphqlOperationKind.subscription,
            ),
            context: ZfaContext.root(),
          )
          .listen(events.add);
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      final id = socket.ofType('subscribe').single['id'];
      socket.emit(
        jsonEncode(<String, Object?>{
          'id': id,
          'type': 'next',
          'payload': <String, Object?>{
            'data': <String, Object?>{'tick': 1},
          },
        }),
      );
      socket.emit(
        jsonEncode(<String, Object?>{
          'id': id,
          'type': 'next',
          'payload': <String, Object?>{
            'data': <String, Object?>{'tick': 2},
          },
        }),
      );
      socket.emit(jsonEncode(<String, Object?>{'id': id, 'type': 'complete'}));
      await subscription.asFuture<void>();
      expect(events, hasLength(2));
      expect(events[0].valueOrNull!.data, <String, Object?>{'tick': 1});
      expect(events[1].valueOrNull!.data, <String, Object?>{'tick': 2});
      await transport.close();
    });

    test('an error event emits a failure and closes', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final events = <Result<GraphqlWireResponse, AppFailure>>[];
      // ignore: cancel_subscriptions
      final subscription = transport
          .subscribe(
            const GraphqlRequest(
              document: 'subscription { tick }',
              kind: GraphqlOperationKind.subscription,
            ),
            context: ZfaContext.root(),
          )
          .listen(events.add);
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      socket.emit(
        jsonEncode(<String, Object?>{
          'id': socket.ofType('subscribe').single['id'],
          'type': 'error',
          'payload': <Object?>[
            <String, Object?>{'message': 'kaput'},
          ],
        }),
      );
      await subscription.asFuture<void>();
      expect(events.single.errorOrNull, isA<NetworkFailure>());
      await transport.close();
    });

    test('cancelling the stream sends complete', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final subscription = transport
          .subscribe(
            const GraphqlRequest(
              document: 'subscription { tick }',
              kind: GraphqlOperationKind.subscription,
            ),
            context: ZfaContext.root(),
          )
          .listen((_) {});
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      expect(transport.activeSubscriptionCount, 1);
      await subscription.cancel();
      expect(transport.activeSubscriptionCount, 0);
      expect(socket.ofType('complete'), hasLength(1));
      await transport.close();
    });

    test(
      'cancelling before the handshake finishes registers nothing',
      () async {
        final ready = Completer<void>();
        final socket = FakeGraphqlSocket(ready: ready.future);
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) => socket,
        );
        final events = <Result<GraphqlWireResponse, AppFailure>>[];
        final subscription = transport
            .subscribe(
              const GraphqlRequest(
                document: 'subscription { tick }',
                kind: GraphqlOperationKind.subscription,
              ),
              context: ZfaContext.root(),
            )
            .listen(events.add);
        await settle();
        await subscription.cancel();
        ready.complete();
        await settle();
        socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
        await settle();
        expect(transport.activeSubscriptionCount, 0);
        expect(socket.ofType('subscribe'), isEmpty);
        expect(events, isEmpty);
        await transport.close();
      },
    );

    test(
      'an already-cancelled context fails before registering on a warm socket',
      () async {
        final socket = FakeGraphqlSocket();
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) => socket,
        );
        // Warm the connection so `_ensureConnected` answers synchronously.
        final warm = transport.send(
          const GraphqlRequest(document: 'query { warm }'),
          context: ZfaContext.root(),
        );
        await settle();
        socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
        await settle();
        socket.emit(
          jsonEncode(<String, Object?>{
            'id': socket.ofType('subscribe').single['id'],
            'type': 'next',
            'payload': <String, Object?>{'data': <String, Object?>{}},
          }),
        );
        await warm;

        final token = CancellationToken()..cancel('operator');
        final events = <Result<GraphqlWireResponse, AppFailure>>[];
        // ignore: cancel_subscriptions
        final subscription = transport
            .subscribe(
              const GraphqlRequest(
                document: 'subscription { tick }',
                kind: GraphqlOperationKind.subscription,
              ),
              context: ZfaContext.root(cancellation: token),
            )
            .listen(events.add);
        await subscription.asFuture<void>();
        expect(events.single.errorOrNull, isA<CancelledFailure>());
        // Only the warm-up call's frame: nothing was registered or sent.
        expect(socket.ofType('subscribe'), hasLength(1));
        expect(transport.activeSubscriptionCount, 0);
        await transport.close();
      },
    );

    test(
      'a context cancelled as the warm handshake resumes registers nothing',
      () async {
        final socket = FakeGraphqlSocket();
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) => socket,
        );
        // Warm the connection so `_ensureConnected` answers synchronously.
        final warm = transport.send(
          const GraphqlRequest(document: 'query { warm }'),
          context: ZfaContext.root(),
        );
        await settle();
        socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
        await settle();
        socket.emit(
          jsonEncode(<String, Object?>{
            'id': socket.ofType('subscribe').single['id'],
            'type': 'next',
            'payload': <String, Object?>{'data': <String, Object?>{}},
          }),
        );
        await warm;

        final token = CancellationToken();
        final events = <Result<GraphqlWireResponse, AppFailure>>[];
        // ignore: cancel_subscriptions
        final subscription = transport
            .subscribe(
              const GraphqlRequest(
                document: 'subscription { tick }',
                kind: GraphqlOperationKind.subscription,
              ),
              context: ZfaContext.root(cancellation: token),
            )
            .listen(events.add);
        // onListen resumes from its await on a microtask; cancel before it.
        token.cancel('operator');
        await subscription.asFuture<void>();
        expect(events.single.errorOrNull, isA<CancelledFailure>());
        // Only the warm-up call's frame: nothing was registered or sent.
        expect(socket.ofType('subscribe'), hasLength(1));
        expect(transport.activeSubscriptionCount, 0);
        await transport.close();
      },
    );

    test('cancelling the context ends an acked subscription', () async {
      final socket = FakeGraphqlSocket();
      final token = CancellationToken();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final events = <Result<GraphqlWireResponse, AppFailure>>[];
      // ignore: cancel_subscriptions
      final subscription = transport
          .subscribe(
            const GraphqlRequest(
              document: 'subscription { tick }',
              kind: GraphqlOperationKind.subscription,
            ),
            context: ZfaContext.root(cancellation: token),
          )
          .listen(events.add);
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      expect(transport.activeSubscriptionCount, 1);
      token.cancel('operator');
      await subscription.asFuture<void>();
      expect(events.single.errorOrNull, isA<CancelledFailure>());
      expect(transport.activeSubscriptionCount, 0);
      expect(socket.ofType('complete'), hasLength(1));
      await transport.close();
    });

    test(
      'a context cancel releases the entry before the stream is done',
      () async {
        final socket = FakeGraphqlSocket();
        final token = CancellationToken();
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) => socket,
        );
        final events = <Result<GraphqlWireResponse, AppFailure>>[];
        // ignore: cancel_subscriptions
        final subscription = transport
            .subscribe(
              const GraphqlRequest(
                document: 'subscription { tick }',
                kind: GraphqlOperationKind.subscription,
              ),
              context: ZfaContext.root(cancellation: token),
            )
            .listen(events.add);
        await settle();
        socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
        await settle();
        // Pause so the done event (and the teardown it triggers) is not
        // delivered yet: the failure path itself must release the entry and
        // send `complete`, not the stream teardown that runs afterwards.
        subscription.pause();
        token.cancel('operator');
        await settle();
        expect(transport.activeSubscriptionCount, 0);
        expect(socket.ofType('complete'), hasLength(1));
        subscription.resume();
        await subscription.cancel();
        await transport.close();
      },
    );

    test('an elapsed deadline ends an acked subscription', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final events = <Result<GraphqlWireResponse, AppFailure>>[];
      // ignore: cancel_subscriptions
      final subscription = transport
          .subscribe(
            const GraphqlRequest(
              document: 'subscription { tick }',
              kind: GraphqlOperationKind.subscription,
            ),
            context: ZfaContext.root(
              // A wall-clock deadline, not a fake one: it must outlast the
              // handshake + ack on a cold or loaded host, or the deadline can
              // fire before the ack is processed and race the assertion below.
              deadline: DateTime.now().add(const Duration(seconds: 1)),
            ),
          )
          .listen(events.add);
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      expect(transport.activeSubscriptionCount, 1);
      await subscription.asFuture<void>();
      expect(events.single.errorOrNull, isA<TimeoutFailure>());
      expect(transport.activeSubscriptionCount, 0);
      expect(socket.ofType('complete'), hasLength(1));
      await transport.close();
    });

    test('a subscription fails on the virtual clock while live', () async {
      final contextClock = ZfaVirtualClock(1);
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final events = <Result<GraphqlWireResponse, AppFailure>>[];
      // ignore: cancel_subscriptions
      final subscription = transport
          .subscribe(
            const GraphqlRequest(
              document: 'subscription { tick }',
              kind: GraphqlOperationKind.subscription,
            ),
            context: ZfaContext.root(
              clock: contextClock,
              deadline: contextClock.now.add(const Duration(seconds: 30)),
            ),
          )
          .listen(events.add);
      try {
        await settle();
        socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
        await settle();
        expect(transport.activeSubscriptionCount, 1);
        // The server never sends a next; the context deadline must end the
        // live subscription through the clock seam. Unfixed, the subscription
        // stays open and the guard turns this red.
        contextClock.advance(const Duration(seconds: 60));
        await subscription.asFuture<void>().timeout(const Duration(seconds: 3));
        expect(events.single.errorOrNull, isA<TimeoutFailure>());
        expect(transport.activeSubscriptionCount, 0);
        expect(socket.ofType('complete'), hasLength(1));
      } finally {
        await subscription.cancel();
        await transport.close();
      }
    });

    test('a context cancel racing a stream cancel settles once', () async {
      final socket = FakeGraphqlSocket();
      final token = CancellationToken();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final events = <Result<GraphqlWireResponse, AppFailure>>[];
      final subscription = transport
          .subscribe(
            const GraphqlRequest(
              document: 'subscription { tick }',
              kind: GraphqlOperationKind.subscription,
            ),
            context: ZfaContext.root(cancellation: token),
          )
          .listen(events.add);
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      // The context signal is delivered on a microtask; the stream cancel
      // runs first and detaches it, so the queued signal must be a no-op.
      token.cancel('operator');
      await subscription.cancel();
      await settle();
      expect(events, isEmpty);
      await transport.close();
    });

    test('a connect failure is delivered then the stream closes', () async {
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => FakeGraphqlSocket(
          ready: Future<void>.error(StateError('no route')),
        ),
      );
      final events = await transport
          .subscribe(
            const GraphqlRequest(
              document: 'subscription { tick }',
              kind: GraphqlOperationKind.subscription,
            ),
            context: ZfaContext.root(),
          )
          .toList();
      expect(events.single.errorOrNull, isA<UnexpectedFailure>());
      await transport.close();
    });

    test('a subscribe with a non-json-encodable variable fails closed instead of hanging', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      addTearDown(transport.close);
      final events = <Result<GraphqlWireResponse, AppFailure>>[];
      // ignore: cancel_subscriptions
      var closed = false;
      final subscription = transport
          .subscribe(
            GraphqlRequest(
              document: 'subscription { tick }',
              kind: GraphqlOperationKind.subscription,
              variables: <String, Object?>{'at': DateTime.now()},
            ),
            context: ZfaContext.root(),
          )
          .listen(events.add, onDone: () => closed = true);
      addTearDown(subscription.cancel);
      await settle();
      // Ack the handshake; the subscribe frame itself is not encodable, so
      // the old _sendTo escaped the error and left the stream open.
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      await settle();

      expect(events, hasLength(1));
      expect(events.single.errorOrNull, isA<NetworkFailure>());
      expect(closed, isTrue);
      expect(transport.activeSubscriptionCount, 0);
    });

    test('a subscribe whose write fails on a warm socket fails closed without a hang', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      addTearDown(transport.close);
      final warm = transport.send(
        const GraphqlRequest(document: 'query { warm }'),
        context: ZfaContext.root(),
      );
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      socket.emit(
        jsonEncode(<String, Object?>{
          'id': socket.ofType('subscribe').single['id'],
          'type': 'next',
          'payload': <String, Object?>{'data': <String, Object?>{}},
        }),
      );
      expect((await warm).isOk, isTrue);
      expect(transport.activeSubscriptionCount, 0);

      // The socket is warm and acked; this subscribe's frame write now
      // fails. The old code registered the entry and ignored the false,
      // leaving the stream open with a live active count.
      socket.throwOnSend = true;
      final events = <Result<GraphqlWireResponse, AppFailure>>[];
      // ignore: cancel_subscriptions
      var closed = false;
      final subscription = transport
          .subscribe(
            const GraphqlRequest(
              document: 'subscription { tick }',
              kind: GraphqlOperationKind.subscription,
            ),
            context: ZfaContext.root(),
          )
          .listen(events.add, onDone: () => closed = true);
      addTearDown(subscription.cancel);
      await settle();

      expect(events, hasLength(1));
      expect(events.single.errorOrNull, isA<NetworkFailure>());
      expect(closed, isTrue);
      expect(transport.activeSubscriptionCount, 0);
    });
  });

  group('WsGraphqlTransport reconnect', () {
    test('the reconnect defaults are five attempts and a 200ms backoff', () {
      final transport = WsGraphqlTransport(endpoint: _endpoint);
      expect(transport.reconnectBackoff, const Duration(milliseconds: 200));
      expect(transport.maxReconnectAttempts, 5);
    });

    test('reconnects and re-subscribes an active subscription', () async {
      final sockets = <FakeGraphqlSocket>[];
      final clock = ZfaVirtualClock(1);
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) {
          final socket = FakeGraphqlSocket();
          sockets.add(socket);
          return socket;
        },
        clock: clock,
        reconnectBackoff: const Duration(milliseconds: 10),
      );
      final subscription = transport
          .subscribe(
            const GraphqlRequest(
              document: 'subscription { tick }',
              kind: GraphqlOperationKind.subscription,
            ),
            context: ZfaContext.root(),
          )
          .listen((_) {});
      await settle();
      sockets[0].emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      expect(sockets[0].ofType('subscribe'), hasLength(1));

      await sockets[0].finish();
      await settle();
      expect(sockets, hasLength(2));
      expect(sockets[1].ofType('connection_init'), hasLength(1));
      sockets[1].emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      expect(sockets[1].ofType('subscribe'), hasLength(1));
      await subscription.cancel();
      await transport.close();
    });

    test(
      'a socket loss right after the reconnect ack re-enters the loop',
      () async {
        final sockets = <FakeGraphqlSocket>[];
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) {
            // Sync delivery lets the test kill the reconnect socket inside the
            // post-ack re-subscribe window, so the loss lands while the guard
            // is still set: the interleaving the guard must survive.
            final socket = FakeGraphqlSocket(sync: sockets.isNotEmpty);
            sockets.add(socket);
            return socket;
          },
          clock: ZfaVirtualClock(1),
          reconnectBackoff: const Duration(milliseconds: 1),
        );
        // ignore: cancel_subscriptions
        final subscription = transport
            .subscribe(
              const GraphqlRequest(
                document: 'subscription { tick }',
                kind: GraphqlOperationKind.subscription,
              ),
              context: ZfaContext.root(),
            )
            .listen((_) {});
        await settle();
        sockets[0].emit(
          jsonEncode(<String, Object?>{'type': 'connection_ack'}),
        );
        await settle();
        await sockets[0].finish();
        await settle();
        expect(sockets, hasLength(2));

        sockets[1].emit(
          jsonEncode(<String, Object?>{'type': 'connection_ack'}),
        );
        await sockets[1].finish();
        await settle();
        // The loss must be recorded and re-entered, not swallowed: a fresh
        // socket owns the still-active subscription.
        expect(sockets, hasLength(3));
        expect(transport.activeSubscriptionCount, 1);
        sockets[2].emit(
          jsonEncode(<String, Object?>{'type': 'connection_ack'}),
        );
        await settle();
        expect(sockets[2].ofType('subscribe'), hasLength(1));
        await subscription.cancel();
        await transport.close();
      },
    );

    test(
      'an ack-then-drop server does not reset the reconnect budget',
      () async {
        final sockets = <FakeGraphqlSocket>[];
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) {
            // Sync delivery lets the drop land inside the post-ack send
            // round: the flapping server this bound must survive.
            final socket = FakeGraphqlSocket(sync: sockets.isNotEmpty);
            sockets.add(socket);
            return socket;
          },
          clock: ZfaVirtualClock(1),
          reconnectBackoff: const Duration(milliseconds: 1),
          maxReconnectAttempts: 2,
        );
        addTearDown(transport.close);
        final events = <Result<GraphqlWireResponse, AppFailure>>[];
        // ignore: cancel_subscriptions
        final subscription = transport
            .subscribe(
              const GraphqlRequest(
                document: 'subscription { tick }',
                kind: GraphqlOperationKind.subscription,
              ),
              context: ZfaContext.root(),
            )
            .listen(events.add);
        await settle();
        sockets[0].emit(
          jsonEncode(<String, Object?>{'type': 'connection_ack'}),
        );
        await settle();
        await sockets[0].finish();
        await settle();
        expect(sockets, hasLength(2));

        // Each reconnect socket acks and is dropped again before the send
        // round settles: the ack must not refill the attempt budget.
        sockets[1].emit(
          jsonEncode(<String, Object?>{'type': 'connection_ack'}),
        );
        await sockets[1].finish();
        await settle();
        expect(sockets, hasLength(3));

        sockets[2].emit(
          jsonEncode(<String, Object?>{'type': 'connection_ack'}),
        );
        await sockets[2].finish();
        await settle();

        // At most the first socket plus one per allowed attempt, and the
        // subscription fails instead of reconnecting forever.
        expect(sockets.length, lessThanOrEqualTo(3));
        expect(events.single.errorOrNull, isA<NetworkFailure>());
        expect(transport.activeSubscriptionCount, 0);
        await subscription.cancel();
        await transport.close();
      },
    );

    test('a later subscription gets a fresh reconnect budget after an episode exhausts', () async {
      final sockets = <FakeGraphqlSocket>[];
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (endpoint) {
          // Socket 1 is the first reconnect attempt and its handshake never
          // routes, so the first episode exhausts on its own; every later
          // socket is a normal, routable connection.
          final socket = FakeGraphqlSocket(
            ready: sockets.length == 1
                ? Future<void>.error(StateError('no route'))
                : null,
          );
          sockets.add(socket);
          return socket;
        },
        clock: ZfaVirtualClock(1),
        reconnectBackoff: const Duration(milliseconds: 1),
        maxReconnectAttempts: 1,
      );
      addTearDown(transport.close);
      const request = GraphqlRequest(
        document: 'subscription { tick }',
        kind: GraphqlOperationKind.subscription,
      );

      // First subscription: socket 0 acked, then dropped. The one allowed
      // reconnect attempt (socket 1) never routes, so the episode exhausts
      // and the first subscription fails.
      final firstEvents = <Result<GraphqlWireResponse, AppFailure>>[];
      // ignore: cancel_subscriptions
      final firstSub = transport
          .subscribe(request, context: ZfaContext.root())
          .listen(firstEvents.add);
      await settle();
      sockets[0].emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      await sockets[0].finish();
      await settle();
      expect(sockets, hasLength(2));
      expect(firstEvents.single.errorOrNull, isA<NetworkFailure>());
      expect(transport.activeSubscriptionCount, 0);

      // A later subscription on the same still-open transport must get a
      // FULL reconnect budget. It connects directly (socket 2, not through
      // _reconnect); when socket 2 drops, a fresh episode must create
      // socket 3 and re-subscribe instead of inheriting the exhausted budget.
      final secondEvents = <Result<GraphqlWireResponse, AppFailure>>[];
      // ignore: cancel_subscriptions
      final secondSub = transport
          .subscribe(request, context: ZfaContext.root())
          .listen(secondEvents.add);
      await settle();
      expect(sockets, hasLength(3)); // socket 2: direct connect, not _reconnect
      sockets[2].emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      await sockets[2].finish();
      await settle();

      // With the reset, the dropped socket 2 triggers a fresh reconnect
      // episode: socket 3 is created, acked, and re-subscribes the live
      // subscription. Without the reset the budget is still spent, so
      // _reconnect exits immediately and fails the second subscription with
      // 'reconnect attempts exhausted' and no socket 3.
      expect(sockets, hasLength(4));
      // _ensureConnected waits for the new socket's ack before re-subscribing,
      // so ack socket 3 and let the episode send the re-subscribe frame.
      sockets[3].emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      expect(
        sockets[3].ofType('subscribe'),
        hasLength(1),
      ); // re-subscribe frame
      expect(secondEvents, isEmpty); // second subscription still alive
      expect(transport.activeSubscriptionCount, 1);

      await secondSub.cancel();
      await firstSub.cancel();
      await transport.close();
    });

    test(
      'a failed re-subscribe on reconnect does not reset the budget',
      () async {
        final sockets = <RecordingSocket>[];
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) {
            final socket = RecordingSocket();
            sockets.add(socket);
            return socket;
          },
          clock: ZfaVirtualClock(1),
          reconnectBackoff: const Duration(milliseconds: 1),
          maxReconnectAttempts: 2,
          ackTimeout: const Duration(milliseconds: 10),
        );
        addTearDown(transport.close);
        final events = <Result<GraphqlWireResponse, AppFailure>>[];
        // ignore: cancel_subscriptions
        final subscription = transport
            .subscribe(
              const GraphqlRequest(
                document: 'subscription { tick }',
                kind: GraphqlOperationKind.subscription,
              ),
              context: ZfaContext.root(),
            )
            .listen(events.add);
        await settle();
        sockets[0].emit(
          jsonEncode(<String, Object?>{'type': 'connection_ack'}),
        );
        await settle();
        expect(sockets[0].ofType('subscribe'), hasLength(1));

        // Socket 0 drops; the reconnect socket acks, but every re-subscribe
        // write fails (throwOnSend). The loop must NOT reset the attempt
        // budget on the failed round: it keeps retrying until the real budget
        // exhausts and fails the subscription, instead of returning as if the
        // re-subscribe had succeeded.
        await sockets[0].finish();
        await settle();
        expect(sockets, hasLength(2));
        sockets[1].throwOnSend = true;
        sockets[1].emit(
          jsonEncode(<String, Object?>{'type': 'connection_ack'}),
        );
        // Bounded so the unfixed tree (which returns after one failed resend
        // and never settles) fails fast instead of hanging the suite.
        await subscription.asFuture<void>().timeout(const Duration(seconds: 5));
        // Both reconnect rounds re-attempted the resend on the (live but
        // unwritable) socket: a reset budget would have returned after the
        // first and left the subscription open. Count send attempts, not
        // frames — a rejected write never reaches FakeGraphqlSocket.sent.
        final resendAttempts = sockets
            .skip(1)
            .fold<int>(
              0,
              (n, s) =>
                  n + s.attemptedTypes.where((t) => t == 'subscribe').length,
            );
        expect(resendAttempts, 2);
        expect(events.single.errorOrNull, isA<NetworkFailure>());
        expect(transport.activeSubscriptionCount, 0);
      },
    );

    test(
      'a socket loss during a reconnect attempt does not start a second loop',
      () async {
        final ready = Completer<void>();
        final sockets = <FakeGraphqlSocket>[];
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) {
            final socket = FakeGraphqlSocket(
              ready: sockets.length == 1 ? ready.future : null,
            );
            sockets.add(socket);
            return socket;
          },
          clock: ZfaVirtualClock(1),
          reconnectBackoff: const Duration(milliseconds: 1),
          maxReconnectAttempts: 2,
        );
        final events = <Result<GraphqlWireResponse, AppFailure>>[];
        // ignore: cancel_subscriptions
        final subscription = transport
            .subscribe(
              const GraphqlRequest(
                document: 'subscription { tick }',
                kind: GraphqlOperationKind.subscription,
              ),
              context: ZfaContext.root(),
            )
            .listen(events.add);
        await settle();
        sockets[0].emit(
          jsonEncode(<String, Object?>{'type': 'connection_ack'}),
        );
        await settle();
        await sockets[0].finish();
        await settle();
        expect(sockets, hasLength(2));
        // The reconnect socket dies before its handshake completes: without a
        // reentrancy guard this spawns a second loop that burns the last
        // attempt on the same in-flight connect.
        sockets[1].emitError(StateError('reconnect socket lost'));
        await settle();
        ready.completeError(StateError('no route'));
        await settle();
        // The single loop spends its second attempt on a fresh socket.
        expect(sockets, hasLength(3));
        sockets[2].emit(
          jsonEncode(<String, Object?>{'type': 'connection_ack'}),
        );
        await settle();
        expect(events, isEmpty);
        expect(transport.activeSubscriptionCount, 1);
        expect(sockets[2].ofType('subscribe'), hasLength(1));
        await subscription.cancel();
        await transport.close();
      },
    );

    test(
      'a loss during the last reconnect attempt still fails the subscription',
      () async {
        final ready = Completer<void>();
        final sockets = <FakeGraphqlSocket>[];
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) {
            final socket = FakeGraphqlSocket(
              ready: sockets.length == 1 ? ready.future : null,
            );
            sockets.add(socket);
            return socket;
          },
          clock: ZfaVirtualClock(1),
          reconnectBackoff: const Duration(milliseconds: 1),
          maxReconnectAttempts: 1,
        );
        final events = <Result<GraphqlWireResponse, AppFailure>>[];
        // ignore: cancel_subscriptions
        final subscription = transport
            .subscribe(
              const GraphqlRequest(
                document: 'subscription { tick }',
                kind: GraphqlOperationKind.subscription,
              ),
              context: ZfaContext.root(),
            )
            .listen(events.add);
        await settle();
        sockets[0].emit(
          jsonEncode(<String, Object?>{'type': 'connection_ack'}),
        );
        await settle();
        await sockets[0].finish();
        await settle();
        expect(sockets, hasLength(2));
        // The reconnect socket dies while the loop is in flight: the loss is
        // recorded, then the attempt itself fails and exhausts the budget.
        sockets[1].emitError(StateError('reconnect socket lost'));
        await settle();
        ready.completeError(StateError('no route'));
        await settle();
        // The loss is observed by the running loop: the active subscription is
        // failed by the exhausted attempt, not left dangling.
        expect(events.single.errorOrNull, isA<NetworkFailure>());
        expect(transport.activeSubscriptionCount, 0);
        await subscription.cancel();
        await transport.close();
      },
    );

    test(
      'a context that expires during reconnect fails the subscription',
      () async {
        final sockets = <FakeGraphqlSocket>[];
        final contextClock = ZfaVirtualClock(1);
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) {
            final socket = FakeGraphqlSocket();
            sockets.add(socket);
            return socket;
          },
          clock: ZfaVirtualClock(2),
          reconnectBackoff: const Duration(milliseconds: 1),
        );
        final events = <Result<GraphqlWireResponse, AppFailure>>[];
        // ignore: cancel_subscriptions
        final subscription = transport
            .subscribe(
              const GraphqlRequest(
                document: 'subscription { tick }',
                kind: GraphqlOperationKind.subscription,
              ),
              context: ZfaContext.root(
                clock: contextClock,
                // Long enough that the real deadline timer cannot fire during
                // the test: the expiry is the clock advancing past it, which is
                // exactly the race the reconnect's abort sweep owns.
                deadline: contextClock.now.add(const Duration(seconds: 30)),
              ),
            )
            .listen(events.add);
        await settle();
        sockets[0].emit(
          jsonEncode(<String, Object?>{'type': 'connection_ack'}),
        );
        await settle();
        expect(transport.activeSubscriptionCount, 1);
        // Attach the completion wait before expiring: with the deadline on
        // the context clock the subscription can fail the instant the clock
        // advances, before the socket is finished, and a late second listener
        // on the stream would never see the terminal event.
        final done = subscription.asFuture<void>().timeout(
          const Duration(seconds: 5),
        );
        // Expire the context without letting its real deadline timer fire.
        contextClock.advance(const Duration(seconds: 60));
        await sockets[0].finish();
        await done;
        expect(events.single.errorOrNull, isA<TimeoutFailure>());
        await transport.close();
      },
    );

    test('fails the subscription when reconnects are exhausted', () async {
      final sockets = <FakeGraphqlSocket>[];
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) {
          final socket = FakeGraphqlSocket();
          sockets.add(socket);
          return socket;
        },
        clock: ZfaVirtualClock(1),
        reconnectBackoff: const Duration(milliseconds: 1),
        maxReconnectAttempts: 1,
        ackTimeout: const Duration(milliseconds: 10),
      );
      final events = <Result<GraphqlWireResponse, AppFailure>>[];
      // ignore: cancel_subscriptions
      final subscription = transport
          .subscribe(
            const GraphqlRequest(
              document: 'subscription { tick }',
              kind: GraphqlOperationKind.subscription,
            ),
            context: ZfaContext.root(),
          )
          .listen(events.add);
      await settle();
      sockets[0].emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      await sockets[0].finish();
      await subscription.asFuture<void>();
      expect(events.single.errorOrNull, isA<NetworkFailure>());
      await transport.close();
    });

    test(
      'an aborted sibling context never fails a live subscription',
      () async {
        final sockets = <FakeGraphqlSocket>[];
        final contextClock = ZfaVirtualClock(1);
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) {
            final socket = FakeGraphqlSocket();
            sockets.add(socket);
            return socket;
          },
          clock: ZfaVirtualClock(2),
          reconnectBackoff: const Duration(milliseconds: 1),
        );
        final expiringEvents = <Result<GraphqlWireResponse, AppFailure>>[];
        final expiringDone = Completer<void>();
        final liveEvents = <Result<GraphqlWireResponse, AppFailure>>[];
        // Registered FIRST, so the reconnect loop meets its context first.
        // It ends by itself when the reconnect fails it, hence no cancel.
        transport
            .subscribe(
              const GraphqlRequest(
                document: 'subscription { doomed }',
                kind: GraphqlOperationKind.subscription,
              ),
              context: ZfaContext.root(
                clock: contextClock,
                // Long enough that the real deadline timer cannot fire during
                // the test: the expiry is the clock advancing past it, which is
                // exactly the race the reconnect's abort sweep owns.
                deadline: contextClock.now.add(const Duration(seconds: 30)),
              ),
            )
            .listen(expiringEvents.add, onDone: expiringDone.complete);
        // ignore: cancel_subscriptions
        final live = transport
            .subscribe(
              const GraphqlRequest(
                document: 'subscription { tick }',
                kind: GraphqlOperationKind.subscription,
              ),
              context: ZfaContext.root(),
            )
            .listen(liveEvents.add);
        await settle();
        sockets[0].emit(
          jsonEncode(<String, Object?>{'type': 'connection_ack'}),
        );
        await settle();
        expect(transport.activeSubscriptionCount, 2);
        // The first context expires without its real deadline timer firing.
        contextClock.advance(const Duration(seconds: 60));
        await sockets[0].finish();
        await settle();
        // Bounded: the sweep must settle the aborted subscription itself, so
        // a mutant that removes it without delivering the failure is a fast
        // red instead of a hung suite.
        await expiringDone.future.timeout(const Duration(seconds: 5));
        expect(expiringEvents.single.errorOrNull, isA<TimeoutFailure>());
        // The sibling's context is live: it must be reconnected, not failed.
        expect(liveEvents, isEmpty);
        expect(transport.activeSubscriptionCount, 1);
        expect(sockets, hasLength(2));
        sockets[1].emit(
          jsonEncode(<String, Object?>{'type': 'connection_ack'}),
        );
        await settle();
        expect(sockets[1].ofType('subscribe'), hasLength(1));
        await live.cancel();
        await transport.close();
      },
    );

    test(
      'a reconnect refreshes connectionParams through the provider',
      () async {
        final sockets = <FakeGraphqlSocket>[];
        var token = 'expired';
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) {
            final socket = FakeGraphqlSocket();
            sockets.add(socket);
            return socket;
          },
          connectionParamsProvider: () async => <String, Object?>{
            'token': token,
          },
          clock: ZfaVirtualClock(1),
          reconnectBackoff: const Duration(milliseconds: 1),
        );
        final subscription = transport
            .subscribe(
              const GraphqlRequest(
                document: 'subscription { tick }',
                kind: GraphqlOperationKind.subscription,
              ),
              context: ZfaContext.root(),
            )
            .listen((_) {});
        await settle();
        expect(
          sockets[0].ofType('connection_init').single['payload'],
          <String, Object?>{'token': 'expired'},
        );
        sockets[0].emit(
          jsonEncode(<String, Object?>{'type': 'connection_ack'}),
        );
        await settle();
        token = 'rotated';
        await sockets[0].finish();
        await settle();
        expect(sockets, hasLength(2));
        expect(
          sockets[1].ofType('connection_init').single['payload'],
          <String, Object?>{'token': 'rotated'},
        );
        await subscription.cancel();
        await transport.close();
      },
    );

    test(
      'the handshake awaits an asynchronous connectionParamsProvider',
      () async {
        final provider = Completer<Map<String, Object?>>();
        final socket = FakeGraphqlSocket();
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) => socket,
          connectionParamsProvider: () => provider.future,
        );
        final future = transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(),
        );
        await settle();
        // The provider is the async refresh seam: init waits for it.
        expect(socket.ofType('connection_init'), isEmpty);
        provider.complete(<String, Object?>{'token': 'late'});
        await settle();
        expect(
          socket.ofType('connection_init').single['payload'],
          <String, Object?>{'token': 'late'},
        );
        socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
        await settle();
        socket.emit(
          jsonEncode(<String, Object?>{
            'id': socket.ofType('subscribe').single['id'],
            'type': 'next',
            'payload': <String, Object?>{'data': <String, Object?>{}},
          }),
        );
        expect((await future).isOk, isTrue);
        await transport.close();
      },
    );

    test('a hung connectionParamsProvider is bounded by ackTimeout', () async {
      final provider = Completer<Map<String, Object?>>();
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
        connectionParamsProvider: () => provider.future,
        ackTimeout: const Duration(milliseconds: 20),
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      // The provider never completes: the handshake must not wait forever.
      expect(socket.ofType('connection_init'), isEmpty);
      final result = await future;
      expect(result.errorOrNull, isA<TimeoutFailure>());
      // The socket was released, not left wedged behind the pending provider.
      expect(socket.closeCount, greaterThanOrEqualTo(1));
      await transport.close();
    });

    test('a cancelled context during the connectionParamsProvider await fails promptly', () async {
      final provider = Completer<Map<String, Object?>>();
      final socket = FakeGraphqlSocket();
      final token = CancellationToken();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
        connectionParamsProvider: () => provider.future,
        ackTimeout: const Duration(seconds: 30),
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(cancellation: token),
      );
      await settle();
      // The provider never completes: the context's cancel must win over
      // the ack wait instead of leaving the handshake wedged.
      token.cancel('operator');
      final result = await future.timeout(const Duration(seconds: 5));
      expect(result.errorOrNull, isA<CancelledFailure>());
      expect(socket.ofType('connection_init'), isEmpty);
      await transport.close();
    });

    test('a socket loss during the connectionParamsProvider await returns promptly', () async {
      final provider = Completer<Map<String, Object?>>();
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
        connectionParamsProvider: () => provider.future,
        ackTimeout: const Duration(seconds: 30),
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      await socket.finish();
      await settle();
      provider.complete(<String, Object?>{'token': 'late'});
      // The loss is observed as soon as the provider resolves: no
      // connection_init into the void, no ackTimeout wait.
      final result = await future.timeout(const Duration(seconds: 5));
      expect(result.errorOrNull, isA<NetworkFailure>());
      expect(socket.ofType('connection_init'), isEmpty);
      await transport.close();
    });

    test('a cancelled context during the connectionParamsProvider await settles the connect', () async {
      final cancellation = CancellationToken();
      final provider = Completer<Map<String, Object?>>();
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
        connectionParamsProvider: () => provider.future,
        ackTimeout: const Duration(seconds: 30),
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(cancellation: cancellation),
      );
      await settle();
      expect(socket.ofType('connection_init'), isEmpty);
      cancellation.cancel();
      // The provider never resolves: cancellation alone must settle the
      // connect promptly instead of waiting for the provider or the ack.
      final result = await future.timeout(const Duration(seconds: 5));
      expect(result.errorOrNull, isA<CancelledFailure>());
      expect(socket.ofType('connection_init'), isEmpty);
      await transport.close();
    });

    test('a throwing connectionParamsProvider settles the connect and the next one succeeds', () async {
      final sockets = <FakeGraphqlSocket>[];
      var calls = 0;
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) {
          final socket = FakeGraphqlSocket();
          sockets.add(socket);
          return socket;
        },
        connectionParamsProvider: () async {
          calls++;
          if (calls == 1) throw StateError('provider exploded');
          return <String, Object?>{'token': 'rotated'};
        },
      );
      final failed = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      expect(failed.errorOrNull, isA<UnexpectedFailure>());

      final retried = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      expect(sockets, hasLength(2));
      expect(
        sockets[1].ofType('connection_init').single['payload'],
        <String, Object?>{'token': 'rotated'},
      );
      sockets[1].emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      sockets[1].emit(
        jsonEncode(<String, Object?>{
          'id': sockets[1].ofType('subscribe').single['id'],
          'type': 'next',
          'payload': <String, Object?>{'data': <String, Object?>{}},
        }),
      );
      expect((await retried).isOk, isTrue);
      await transport.close();
    });
  });

  group('WsGraphqlTransport lifecycle', () {
    test('close releases the socket once and is idempotent', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final subscription = transport
          .subscribe(
            const GraphqlRequest(
              document: 'subscription { tick }',
              kind: GraphqlOperationKind.subscription,
            ),
            context: ZfaContext.root(),
          )
          .listen((_) {});
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      await transport.close();
      await transport.close();
      expect(transport.isClosed, isTrue);
      expect(socket.closeCount, greaterThanOrEqualTo(1));
      await subscription.cancel();
    });

    test('send after close is a typed failure', () async {
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => FakeGraphqlSocket(),
      );
      await transport.close();
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isA<UnexpectedFailure>());
    });

    test('closing while a call is pending settles it', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      await transport.close();
      expect((await future).errorOrNull, isA<CancelledFailure>());
    });

    test('a subscription opened after close fails immediately', () async {
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => FakeGraphqlSocket(),
      );
      await transport.close();
      final events = await transport
          .subscribe(
            const GraphqlRequest(document: 'subscription { x }'),
            context: ZfaContext.root(),
          )
          .toList();
      expect(events.single.errorOrNull, isA<UnexpectedFailure>());
    });

    test('a deadline that elapses after close is dropped', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final events = <Result<GraphqlWireResponse, AppFailure>>[];
      // The deadline timer is a real timer, so the test waits for the timer
      // itself instead of racing a fixed sleep against it: the branch under
      // test only runs when the timer fires after the controller is closed.
      final deadlineFired = Completer<void>();
      final zone = Zone.current.fork(
        specification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, callback) =>
              parent.createTimer(zone, duration, () {
                if (duration < const Duration(seconds: 1) &&
                    !deadlineFired.isCompleted) {
                  deadlineFired.complete();
                }
                callback();
              }),
        ),
      );
      // ignore: cancel_subscriptions
      final subscription = zone.run(
        () => transport
            .subscribe(
              const GraphqlRequest(
                document: 'subscription { tick }',
                kind: GraphqlOperationKind.subscription,
              ),
              context: ZfaContext.root(
                deadline: DateTime.now().add(const Duration(milliseconds: 500)),
              ),
            )
            .listen(events.add),
      );
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      expect(transport.activeSubscriptionCount, 1);
      // Pause keeps the done event (and the teardown it triggers) queued, so
      // the deadline timer is still armed when it fires against the already
      // closed controller.
      subscription.pause();
      await transport.close();
      await deadlineFired.future.timeout(const Duration(seconds: 10));
      subscription.resume();
      await subscription.cancel();
      expect(events, isEmpty);
    });
  });
  group('WsGraphqlTransport edges', () {
    test(
      'the default connector speaks the protocol over a real socket',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final sockets = <WebSocket>[];
        final requestedProtocols = <String?>[];
        addTearDown(() async {
          for (final socket in sockets) {
            await socket.close();
          }
        });
        server.listen((request) async {
          requestedProtocols.add(
            request.headers.value('sec-websocket-protocol'),
          );
          final socket = await WebSocketTransformer.upgrade(request);
          sockets.add(socket);
          socket.listen((raw) {
            final message = (jsonDecode(raw as String) as Map)
                .cast<String, Object?>();
            if (message['type'] == 'connection_init') {
              socket.add(
                jsonEncode(<String, Object?>{'type': 'connection_ack'}),
              );
            } else if (message['type'] == 'subscribe') {
              socket.add(
                jsonEncode(<String, Object?>{
                  'id': message['id'],
                  'type': 'next',
                  'payload': <String, Object?>{
                    'data': <String, Object?>{'x': 1},
                  },
                }),
              );
              socket.add(
                jsonEncode(<String, Object?>{
                  'id': message['id'],
                  'type': 'complete',
                }),
              );
            }
          });
        });
        final transport = WsGraphqlTransport(
          endpoint: Uri.parse('ws://127.0.0.1:${server.port}/graphql'),
        );
        final result = await transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(),
        );
        expect(result.valueOrNull!.data, <String, Object?>{'x': 1});
        expect(requestedProtocols.single, 'graphql-transport-ws');
        await transport.close();
      },
    );

    test('reuses one connection across calls', () async {
      final socket = FakeGraphqlSocket();
      var connects = 0;
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) {
          connects++;
          return socket;
        },
      );
      final context = ZfaContext.root();
      final first = transport.send(
        const GraphqlRequest(document: 'query { a }'),
        context: context,
      );
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      socket.emit(
        jsonEncode(<String, Object?>{
          'id': socket.ofType('subscribe').single['id'],
          'type': 'next',
          'payload': <String, Object?>{
            'data': <String, Object?>{'a': 1},
          },
        }),
      );
      expect((await first).isOk, isTrue);

      final second = transport.send(
        const GraphqlRequest(document: 'query { b }'),
        context: context,
      );
      await settle();
      socket.emit(
        jsonEncode(<String, Object?>{
          'id': socket.ofType('subscribe').last['id'],
          'type': 'next',
          'payload': <String, Object?>{
            'data': <String, Object?>{'b': 2},
          },
        }),
      );
      expect((await second).valueOrNull!.data, <String, Object?>{'b': 2});
      expect(socket.ofType('connection_init'), hasLength(1));
      expect(connects, 1);
      await transport.close();
    });

    test('cancelling while awaiting the answer sends complete', () async {
      final socket = FakeGraphqlSocket();
      final token = CancellationToken();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(cancellation: token),
      );
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      token.cancel('operator');
      expect((await future).errorOrNull, isA<CancelledFailure>());
      expect(socket.ofType('complete'), hasLength(1));
      await transport.close();
    });

    test('close settles an in-flight unary call', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      await transport.close();
      expect((await future).errorOrNull, isA<CancelledFailure>());
    });

    test('an error payload shaped as a map is decoded', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      socket.emit(
        jsonEncode(<String, Object?>{
          'id': socket.ofType('subscribe').single['id'],
          'type': 'error',
          'payload': <String, Object?>{
            'errors': <Object?>[
              <String, Object?>{'message': 'mapped'},
            ],
          },
        }),
      );
      expect((await future).errorOrNull!.message, 'mapped');
      await transport.close();
    });

    test('socket loss before the ack fails the call', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      socket.emitError(StateError('boom'));
      expect((await future).errorOrNull, isA<UnexpectedFailure>());
      await transport.close();
    });

    test('a subscription racing close fails with the closed state', () async {
      final socket = FakeGraphqlSocket();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      // Warm the connection so `_ensureConnected` answers synchronously.
      final warm = transport.send(
        const GraphqlRequest(document: 'query { warm }'),
        context: ZfaContext.root(),
      );
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      socket.emit(
        jsonEncode(<String, Object?>{
          'id': socket.ofType('subscribe').single['id'],
          'type': 'next',
          'payload': <String, Object?>{'data': <String, Object?>{}},
        }),
      );
      await warm;

      final events = <Result<GraphqlWireResponse, AppFailure>>[];
      // ignore: cancel_subscriptions
      final subscription = transport
          .subscribe(
            const GraphqlRequest(
              document: 'subscription { tick }',
              kind: GraphqlOperationKind.subscription,
            ),
            context: ZfaContext.root(),
          )
          .listen(events.add);
      // Close before the onListen continuation resumes.
      await transport.close();
      await subscription.asFuture<void>();
      expect(events.single.errorOrNull, isA<UnexpectedFailure>());
    });

    test('the reconnect sweep fails a subscription whose budget is exhausted mid-flight', () async {
      final sockets = <FakeGraphqlSocket>[];
      final ledger = ZfaCostLedger(
        limits: const CostBudget(maxTokens: 1, maxUsd: 0, maxRequests: 0),
      );
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) {
          final socket = FakeGraphqlSocket();
          sockets.add(socket);
          return socket;
        },
        clock: ZfaVirtualClock(1),
        reconnectBackoff: const Duration(milliseconds: 1),
        maxReconnectAttempts: 1,
      );
      final events = <Result<GraphqlWireResponse, AppFailure>>[];
      // ignore: cancel_subscriptions
      final subscription = transport
          .subscribe(
            const GraphqlRequest(
              document: 'subscription { tick }',
              kind: GraphqlOperationKind.subscription,
            ),
            context: ZfaContext.root(costLedger: ledger),
          )
          .listen(events.add);
      try {
        await settle();
        sockets[0].emit(
          jsonEncode(<String, Object?>{'type': 'connection_ack'}),
        );
        await settle();
        expect(transport.activeSubscriptionCount, 1);
        // Exhaust the budget after the subscription is live. There is no
        // deadline timer and no cancel signal for this abort, so the
        // subscription stays active and only the reconnect sweep (or the
        // _connect abort check on the re-connect) can fail it.
        ledger.recordCost(tokens: 1);
        await sockets[0].finish();
        await subscription.asFuture<void>().timeout(const Duration(seconds: 5));
        expect(events.single.errorOrNull, isA<AppFailure>());
        expect(
          events.single.errorOrNull!.message,
          contains('CostBudget exhausted'),
        );
      } finally {
        await subscription.cancel();
        await transport.close();
      }
    });

    test('a cancelled context fails the reconnected subscription', () async {
      final sockets = <FakeGraphqlSocket>[];
      final token = CancellationToken();
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) {
          final socket = FakeGraphqlSocket();
          sockets.add(socket);
          return socket;
        },
        clock: ZfaVirtualClock(1),
        reconnectBackoff: const Duration(milliseconds: 1),
        maxReconnectAttempts: 1,
      );
      final events = <Result<GraphqlWireResponse, AppFailure>>[];
      // ignore: cancel_subscriptions
      final subscription = transport
          .subscribe(
            const GraphqlRequest(
              document: 'subscription { tick }',
              kind: GraphqlOperationKind.subscription,
            ),
            context: ZfaContext.root(cancellation: token),
          )
          .listen(events.add);
      await settle();
      sockets[0].emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      token.cancel('operator');
      await sockets[0].finish();
      await subscription.asFuture<void>();
      expect(events.single.errorOrNull, isA<CancelledFailure>());
      await transport.close();
    });
  });

  group('WsGraphqlTransport typed-clause coverage (disconnect close / provider Exception)', () {
    test(
      'connect maps a plain Exception from connectionParamsProvider to Err',
      () async {
        final sockets = <FakeGraphqlSocket>[];
        var calls = 0;
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) {
            final socket = FakeGraphqlSocket();
            sockets.add(socket);
            return socket;
          },
          connectionParamsProvider: () async {
            calls++;
            if (calls == 1) throw Exception('provider boom');
            return <String, Object?>{'token': 'rotated'};
          },
        );
        final failed = await transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(),
        );
        expect(failed.errorOrNull, isA<AppFailure>());

        final retried = transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(),
        );
        await settle();
        expect(sockets, hasLength(2));
        sockets[1].emit(
          jsonEncode(<String, Object?>{'type': 'connection_ack'}),
        );
        await settle();
        sockets[1].emit(
          jsonEncode(<String, Object?>{
            'id': sockets[1].ofType('subscribe').single['id'],
            'type': 'next',
            'payload': <String, Object?>{'data': <String, Object?>{}},
          }),
        );
        expect((await retried).isOk, isTrue);
        await transport.close();
      },
    );

    test('ack timeout with an Exception-throwing close is swallowed', () async {
      final socket = FakeGraphqlSocket()..closeError = Exception('close boom');
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
        ackTimeout: const Duration(milliseconds: 20),
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isA<TimeoutFailure>());
      expect(socket.closeCount, greaterThanOrEqualTo(1));
      await transport.close();
    });

    test('ack timeout with an Error-throwing close is swallowed', () async {
      final socket = FakeGraphqlSocket()..closeError = StateError('close boom');
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
        ackTimeout: const Duration(milliseconds: 20),
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isA<TimeoutFailure>());
      expect(socket.closeCount, greaterThanOrEqualTo(1));
      await transport.close();
    });

    test(
      'ack timeout with an AppFailure-throwing close is swallowed',
      () async {
        final socket = FakeGraphqlSocket()
          ..closeError = AppFailure.timeout(message: 'close boom');
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) => socket,
          ackTimeout: const Duration(milliseconds: 20),
        );
        final result = await transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(),
        );
        expect(result.errorOrNull, isA<TimeoutFailure>());
        expect(socket.closeCount, greaterThanOrEqualTo(1));
        await transport.close();
      },
    );

    test('close with an arbitrary-Object-throwing close completes', () async {
      final socket = FakeGraphqlSocket()..closeError = 'boom';
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
      );
      final pending = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await settle();
      socket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
      await settle();
      socket.emit(
        jsonEncode(<String, Object?>{
          'id': socket.ofType('subscribe').single['id'],
          'type': 'next',
          'payload': <String, Object?>{'data': <String, Object?>{}},
        }),
      );
      expect((await pending).isOk, isTrue);
      await expectLater(transport.close(), completes);
      expect(transport.isClosed, isTrue);
    });

    test(
      'ack timeout with an arbitrary-Object-throwing close does not throw',
      () async {
        final socket = FakeGraphqlSocket()..closeError = 'boom';
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) => socket,
          ackTimeout: const Duration(milliseconds: 20),
        );
        final result = await transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(),
        );
        expect(result.errorOrNull, isA<TimeoutFailure>());
        expect(socket.closeCount, greaterThanOrEqualTo(1));
        await expectLater(transport.close(), completes);
      },
    );
  });

  group('WsGraphqlTransport connect fencing', () {
    test(
      'a hung connect fails on connectTimeout and the transport recovers',
      () async {
        final ready = Completer<void>();
        final sockets = <FakeGraphqlSocket>[];
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (uri) {
            final socket = FakeGraphqlSocket(
              ready: sockets.isEmpty ? ready.future : null,
            );
            sockets.add(socket);
            return socket;
          },
          connectTimeout: const Duration(milliseconds: 50),
          ackTimeout: const Duration(seconds: 10),
        );
        addTearDown(transport.close);
        final started = DateTime.now();
        final first = await transport
            .send(
              const GraphqlRequest(document: 'query { first }'),
              context: ZfaContext.root(),
            )
            .timeout(const Duration(seconds: 5));
        expect(
          DateTime.now().difference(started),
          lessThan(const Duration(seconds: 1)),
        );
        expect(first.errorOrNull, isA<TimeoutFailure>());
        expect(transport.isClosed, isFalse);
        expect(sockets[0].closeCount, greaterThanOrEqualTo(1));
        // The abandoned socket's late-ready is inert once the fence fired.
        ready.complete();
        // Recovery: a fresh socket connects and serves the operation.
        final second = transport.send(
          const GraphqlRequest(document: 'query { second }'),
          context: ZfaContext.root(),
        );
        await settle();
        sockets[1].emit(
          jsonEncode(<String, Object?>{'type': 'connection_ack'}),
        );
        await settle();
        sockets[1].emit(
          jsonEncode(<String, Object?>{
            'id': sockets[1].ofType('subscribe').single['id'],
            'type': 'next',
            'payload': <String, Object?>{
              'data': <String, Object?>{'ok': 1},
            },
          }),
        );
        expect((await second).isOk, isTrue);
        expect(sockets[1].closeCount, 0);
      },
    );

    test('a hung connect resolves to CancelledFailure when the context is cancelled', () async {
      final ready = Completer<void>();
      final socket = FakeGraphqlSocket(ready: ready.future);
      final transport = WsGraphqlTransport(
        endpoint: _endpoint,
        connector: (_) => socket,
        ackTimeout: const Duration(seconds: 10),
      );
      addTearDown(transport.close);
      final token = CancellationToken();
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(cancellation: token),
      );
      await settle();
      token.cancel('operator');
      final result = await future.timeout(const Duration(seconds: 5));
      expect(result.errorOrNull, isA<CancelledFailure>());
      expect(socket.closeCount, greaterThanOrEqualTo(1));
      ready.complete();
    });

    test(
      'a hung connect fails on the context deadline under a virtual clock',
      () async {
        final ready = Completer<void>();
        final socket = FakeGraphqlSocket(ready: ready.future);
        final clock = ZfaVirtualClock(1);
        final transport = WsGraphqlTransport(
          endpoint: _endpoint,
          connector: (_) => socket,
          clock: clock,
          ackTimeout: const Duration(seconds: 10),
        );
        addTearDown(transport.close);
        final context = ZfaContext.root(
          clock: clock,
          deadline: clock.now.add(const Duration(seconds: 30)),
        );
        final future = transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: context,
        );
        await settle();
        clock.advance(const Duration(seconds: 60));
        final result = await future.timeout(const Duration(seconds: 5));
        expect(result.errorOrNull, isA<TimeoutFailure>());
        expect(socket.closeCount, greaterThanOrEqualTo(1));
        ready.complete();
      },
    );
  });
}
