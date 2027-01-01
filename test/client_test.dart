import 'dart:async';

import 'package:test/test.dart';
import 'package:zuraffa_core/zuraffa_core.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

final class FakeTransport implements GraphqlTransport {
  FakeTransport({this.sendHandler, this.subscribeHandler});

  final List<GraphqlRequest> sent = <GraphqlRequest>[];
  final List<GraphqlRequest> subscribed = <GraphqlRequest>[];
  bool closed = false;
  Future<Result<GraphqlWireResponse, AppFailure>> Function(GraphqlRequest)?
  sendHandler;
  Stream<Result<GraphqlWireResponse, AppFailure>> Function(GraphqlRequest)?
  subscribeHandler;

  @override
  Future<Result<GraphqlWireResponse, AppFailure>> send(
    GraphqlRequest request, {
    required ZfaContext context,
  }) {
    sent.add(request);
    final handler = sendHandler;
    if (handler != null) return handler(request);
    return Future<Result<GraphqlWireResponse, AppFailure>>.value(
      const Ok(GraphqlWireResponse()),
    );
  }

  @override
  Stream<Result<GraphqlWireResponse, AppFailure>> subscribe(
    GraphqlRequest request, {
    required ZfaContext context,
  }) {
    subscribed.add(request);
    final handler = subscribeHandler;
    if (handler != null) return handler(request);
    return Stream<Result<GraphqlWireResponse, AppFailure>>.value(
      const Ok(GraphqlWireResponse()),
    );
  }

  @override
  Future<void> close() async {
    closed = true;
  }
}

GraphqlOperation<Map<String, Object?>, String> _operation({
  GraphqlOperationKind kind = GraphqlOperationKind.query,
  ZorphyBoundaryResult<String> Function(Map<String, Object?>)? decode,
}) {
  return GraphqlOperation<Map<String, Object?>, String>(
    document: 'query Q(\$id: ID!) { name }',
    operationName: 'Q',
    kind: kind,
    decodeData: decode ?? (data) => BoundaryOk(data['name']! as String),
  );
}

void main() {
  group('GraphqlClient.execute', () {
    test('decodes the payload and keeps errors, headers and status', () async {
      final transport = FakeTransport(
        sendHandler: (request) async => const Ok(
          GraphqlWireResponse(
            data: <String, Object?>{'name': 'zuraffa'},
            errors: <GraphqlError>[GraphqlError(message: 'partial')],
            extensions: <String, Object?>{'cost': 1},
            headers: <String, String>{'x-token': 'rotated'},
            statusCode: 200,
          ),
        ),
      );
      final client = GraphqlClient(transport: transport);
      final result = await client.execute(
        _operation(),
        variables: <String, Object?>{'id': 'p1'},
        context: ZfaContext.root(),
      );
      final envelope = result.valueOrNull!;
      expect(envelope.data, 'zuraffa');
      expect(envelope.errors.single.message, 'partial');
      expect(envelope.extensions, <String, Object?>{'cost': 1});
      expect(envelope.headers, <String, String>{'x-token': 'rotated'});
      expect(envelope.statusCode, 200);
      expect(transport.sent.single.variables, <String, Object?>{'id': 'p1'});
      expect(transport.sent.single.operationName, 'Q');
    });

    test('a boundary decode failure is a BoundaryViolationFailure', () async {
      final transport = FakeTransport(
        sendHandler: (request) async =>
            const Ok(GraphqlWireResponse(data: <String, Object?>{'name': 7})),
      );
      final client = GraphqlClient(transport: transport);
      final result = await client.execute(
        _operation(
          decode: (data) => const BoundaryErr<String>(
            targetType: 'String',
            violations: <FieldViolation>[
              FieldViolation(path: '/name', expected: 'String', actual: 'int'),
            ],
          ),
        ),
        context: ZfaContext.root(),
      );
      final failure = result.errorOrNull! as BoundaryViolationFailure;
      expect(failure.violations.single.path, '/name');
      expect(failure.message, contains('String'));
    });

    test(
      'a boundary decode violation with wire errors maps the wire error first',
      () async {
        final transport = FakeTransport(
          sendHandler: (request) async => const Ok(
            GraphqlWireResponse(
              data: <String, Object?>{'name': 7},
              errors: <GraphqlError>[
                GraphqlError(
                  message: 'token expired',
                  extensions: <String, Object?>{'code': 'UNAUTHENTICATED'},
                ),
              ],
              statusCode: 401,
            ),
          ),
        );
        final client = GraphqlClient(transport: transport);
        final result = await client.execute(
          _operation(
            decode: (data) => const BoundaryErr<String>(
              targetType: 'String',
              violations: <FieldViolation>[
                FieldViolation(
                  path: '/name',
                  expected: 'String',
                  actual: 'int',
                ),
              ],
            ),
          ),
          context: ZfaContext.root(),
        );
        final failure = result.errorOrNull!;
        expect(failure, isA<UnauthenticatedFailure>());
        expect(failure, isNot(isA<BoundaryViolationFailure>()));
        expect(failure.message, contains('token expired'));
      },
    );

    test(
      'a rate-limited partial response keeps the Retry-After header',
      () async {
        final transport = FakeTransport(
          sendHandler: (request) async => const Ok(
            GraphqlWireResponse(
              data: <String, Object?>{},
              errors: <GraphqlError>[
                GraphqlError(
                  message: 'slow down',
                  extensions: <String, Object?>{'code': 'RATE_LIMITED'},
                ),
              ],
              headers: <String, String>{'retry-after': '30'},
              statusCode: 200,
            ),
          ),
        );
        final client = GraphqlClient(transport: transport);
        final result = await client.execute(
          _operation(),
          context: ZfaContext.root(),
        );
        final failure = result.errorOrNull!;
        expect(failure, isA<RateLimitFailure>());
        expect(
          (failure as RateLimitFailure).retryAfter,
          const Duration(seconds: 30),
        );
      },
    );

    test('errors without data are mapped', () async {
      final transport = FakeTransport(
        sendHandler: (request) async => const Ok(
          GraphqlWireResponse(
            errors: <GraphqlError>[
              GraphqlError(
                message: 'nope',
                extensions: <String, Object?>{'code': 'UNAUTHENTICATED'},
              ),
            ],
            statusCode: 401,
          ),
        ),
      );
      final client = GraphqlClient(transport: transport);
      final result = await client.execute(
        _operation(),
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isA<UnauthenticatedFailure>());
    });

    test('a throwing decoder is normalized to a typed failure', () async {
      final transport = FakeTransport(
        sendHandler: (request) async =>
            const Ok(GraphqlWireResponse(data: <String, Object?>{'name': 'x'})),
      );
      final client = GraphqlClient(transport: transport);
      final result = await client.execute(
        _operation(decode: (data) => throw StateError('bad decoder')),
        context: ZfaContext.root(),
      );
      final failure = result.errorOrNull!;
      expect(failure, isA<UnexpectedFailure>());
      expect(failure.message, contains('bad decoder'));
    });

    test('a throwing decoder keeps the wire errors', () async {
      final transport = FakeTransport(
        sendHandler: (request) async => const Ok(
          GraphqlWireResponse(
            data: <String, Object?>{'viewer': null},
            errors: <GraphqlError>[
              GraphqlError(
                message: 'token expired',
                extensions: <String, Object?>{'code': 'UNAUTHENTICATED'},
              ),
            ],
            statusCode: 401,
          ),
        ),
      );
      final client = GraphqlClient(transport: transport);
      final result = await client.execute(
        _operation(decode: (data) => throw StateError('bad decoder')),
        context: ZfaContext.root(),
      );
      final failure = result.errorOrNull!;
      expect(failure, isA<UnauthenticatedFailure>());
      expect(failure.message, contains('token expired'));
    });

    test('a throwing decoder keeps a non-2xx wire status', () async {
      final transport = FakeTransport(
        sendHandler: (request) async => const Ok(
          GraphqlWireResponse(
            data: <String, Object?>{'name': 'x'},
            statusCode: 401,
          ),
        ),
      );
      final client = GraphqlClient(transport: transport);
      final result = await client.execute(
        _operation(decode: (data) => throw StateError('bad decoder')),
        context: ZfaContext.root(),
      );
      final failure = result.errorOrNull!;
      expect(failure, isA<UnauthenticatedFailure>());
      expect(failure.message, contains('bad decoder'));
    });

    test('a throwing decoder at exactly 400 is an HTTP failure', () async {
      final transport = FakeTransport(
        sendHandler: (request) async => const Ok(
          GraphqlWireResponse(
            data: <String, Object?>{'name': 'x'},
            statusCode: 400,
          ),
        ),
      );
      final client = GraphqlClient(transport: transport);
      final result = await client.execute(
        _operation(decode: (data) => throw TimeoutException('slow')),
        context: ZfaContext.root(),
      );
      // The wire status is 4xx, so the HTTP mapping decides - not the
      // exception's own type: a TimeoutException would be a TimeoutFailure.
      final failure = result.errorOrNull!;
      expect(failure, isA<UnexpectedFailure>());
      expect(failure, isNot(isA<TimeoutFailure>()));
    });

    test(
      'a throwing decoder below the 4xx floor normalizes the error',
      () async {
        final transport = FakeTransport(
          sendHandler: (request) async => const Ok(
            GraphqlWireResponse(
              data: <String, Object?>{'name': 'x'},
              statusCode: 200,
            ),
          ),
        );
        final client = GraphqlClient(transport: transport);
        final result = await client.execute(
          _operation(decode: (data) => throw StateError('bad decoder')),
          context: ZfaContext.root(),
        );
        // 200 is not an HTTP failure: the exception mapping decides. A
        // negative floor would turn every status into one.
        final failure = result.errorOrNull!;
        expect(failure, isA<UnexpectedFailure>());
        expect(failure.message, contains('bad decoder'));
      },
    );

    test('empty data with errors maps the errors', () async {
      final transport = FakeTransport(
        sendHandler: (request) async => const Ok(
          GraphqlWireResponse(
            data: <String, Object?>{},
            errors: <GraphqlError>[
              GraphqlError(
                message: 'token expired',
                extensions: <String, Object?>{'code': 'UNAUTHENTICATED'},
              ),
            ],
            statusCode: 401,
          ),
        ),
      );
      final client = GraphqlClient(transport: transport);
      final result = await client.execute(
        _operation(decode: (data) => const BoundaryOk('fallback')),
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isA<UnauthenticatedFailure>());
    });

    test('an empty response is an UnexpectedFailure', () async {
      final client = GraphqlClient(transport: FakeTransport());
      final result = await client.execute(
        _operation(),
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isA<UnexpectedFailure>());
    });

    test('a transport failure passes through', () async {
      final transport = FakeTransport(
        sendHandler: (request) async =>
            const Err(TimeoutFailure(message: 'slow')),
      );
      final client = GraphqlClient(transport: transport);
      final result = await client.execute(
        _operation(),
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isA<TimeoutFailure>());
    });

    test('a variable encoding error is normalized', () async {
      final transport = FakeTransport();
      final client = GraphqlClient(transport: transport);
      final result = await client.execute(
        GraphqlOperation<int, String>(
          document: 'query { x }',
          decodeData: (data) => const BoundaryOk('x'),
        ),
        variables: 3,
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isA<UnexpectedFailure>());
      expect(transport.sent, isEmpty);
    });

    test('interceptors shape the request before the transport', () async {
      final transport = FakeTransport();
      final client = GraphqlClient(
        transport: transport,
        interceptors: <ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>>[
          HeaderInterceptor(
            headers: (context) => const <String, String>{'x-market': 'tr'},
          ),
        ],
      );
      await client.execute(_operation(), context: ZfaContext.root());
      expect(transport.sent.single.headers['x-market'], 'tr');
    });

    test('an interceptor can short-circuit the transport', () async {
      final transport = FakeTransport();
      final client = GraphqlClient(
        transport: transport,
        interceptors: <ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>>[
          PolicyMiddleware<GraphqlRequest, GraphqlWireResponse>(
            decide: (request, context) =>
                const PolicyDeniedFailure(message: 'denied'),
          ),
        ],
      );
      final result = await client.execute(
        _operation(),
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isA<PolicyDeniedFailure>());
      expect(transport.sent, isEmpty);
    });
  });

  group('GraphqlClient.subscribe', () {
    test('decodes every event', () async {
      final transport = FakeTransport(
        subscribeHandler: (request) =>
            Stream<Result<GraphqlWireResponse, AppFailure>>.fromIterable(
              <Result<GraphqlWireResponse, AppFailure>>[
                const Ok(
                  GraphqlWireResponse(data: <String, Object?>{'name': 'a'}),
                ),
                const Ok(
                  GraphqlWireResponse(data: <String, Object?>{'name': 'b'}),
                ),
              ],
            ),
      );
      final client = GraphqlClient(transport: transport);
      final events = await client
          .subscribe(
            _operation(kind: GraphqlOperationKind.subscription),
            context: ZfaContext.root(),
          )
          .toList();
      expect(events.map((event) => event.valueOrNull!.data), <String>[
        'a',
        'b',
      ]);
    });

    test('shapes the request with GraphqlInterceptor layers', () async {
      final transport = FakeTransport();
      final client = GraphqlClient(
        transport: transport,
        interceptors: <ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>>[
          AuthTokenInterceptor(token: () async => 'secret'),
          HeaderInterceptor(
            headers: (context) => const <String, String>{'x-market': 'tr'},
          ),
          const TelemetryMiddleware<GraphqlRequest, GraphqlWireResponse>(),
        ],
      );
      await client
          .subscribe(
            _operation(kind: GraphqlOperationKind.subscription),
            context: ZfaContext.root(),
          )
          .toList();
      final request = transport.subscribed.single;
      expect(request.headers['authorization'], 'Bearer secret');
      expect(request.headers['x-market'], 'tr');
      expect(request.kind, GraphqlOperationKind.subscription);
    });

    test('a shaping error becomes an Err event', () async {
      final transport = FakeTransport();
      final client = GraphqlClient(
        transport: transport,
        interceptors: <ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>>[
          _ThrowingInterceptor(),
        ],
      );
      final events = await client
          .subscribe(
            _operation(kind: GraphqlOperationKind.subscription),
            context: ZfaContext.root(),
          )
          .toList();
      expect(events.single.errorOrNull, isA<UnexpectedFailure>());
      expect(transport.subscribed, isEmpty);
    });

    test('a throwing decoder becomes a typed Err event', () async {
      final transport = FakeTransport(
        subscribeHandler: (request) =>
            Stream<Result<GraphqlWireResponse, AppFailure>>.value(
              const Ok(
                GraphqlWireResponse(data: <String, Object?>{'name': 'a'}),
              ),
            ),
      );
      final client = GraphqlClient(transport: transport);
      final events = await client
          .subscribe(
            _operation(
              kind: GraphqlOperationKind.subscription,
              decode: (data) => throw StateError('bad decoder'),
            ),
            context: ZfaContext.root(),
          )
          .toList();
      expect(events.single.errorOrNull, isA<UnexpectedFailure>());
    });

    test('a transport error event is preserved', () async {
      final transport = FakeTransport(
        subscribeHandler: (request) =>
            Stream<Result<GraphqlWireResponse, AppFailure>>.value(
              const Err(NetworkFailure(message: 'reset')),
            ),
      );
      final client = GraphqlClient(transport: transport);
      final events = await client
          .subscribe(
            _operation(kind: GraphqlOperationKind.subscription),
            context: ZfaContext.root(),
          )
          .toList();
      expect(events.single.errorOrNull, isA<NetworkFailure>());
    });
  });

  group('GraphqlClient typed-clause coverage (Exception/AppFailure paths)', () {
    test('execute maps an Exception thrown while encoding to Err', () async {
      final op = GraphqlOperation<int, String>(
        document: 'query Q { name }',
        operationName: 'Q',
        decodeData: (data) => BoundaryOk(data['name']! as String),
        encodeVariables: (v) => throw Exception('encode boom'),
      );
      final client = GraphqlClient(transport: FakeTransport());
      final result = await client.execute(
        op,
        variables: 7,
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isNotNull);
      expect(result.errorOrNull, isA<AppFailure>());
    });

    test('execute maps an AppFailure thrown while encoding to Err', () async {
      final op = GraphqlOperation<int, String>(
        document: 'query Q { name }',
        operationName: 'Q',
        decodeData: (data) => BoundaryOk(data['name']! as String),
        encodeVariables: (v) =>
            throw AppFailure.timeout(message: 'encode boom'),
      );
      final client = GraphqlClient(transport: FakeTransport());
      final result = await client.execute(
        op,
        variables: 7,
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isNotNull);
      expect(result.errorOrNull, isA<AppFailure>());
    });

    test('subscribe maps an Exception thrown while shaping to Err', () async {
      final op = GraphqlOperation<int, String>(
        document: 'subscription Q { name }',
        operationName: 'Q',
        kind: GraphqlOperationKind.subscription,
        decodeData: (data) => BoundaryOk(data['name']! as String),
        encodeVariables: (v) => throw Exception('shape boom'),
      );
      final client = GraphqlClient(transport: FakeTransport());
      final events = await client
          .subscribe(op, variables: 7, context: ZfaContext.root())
          .toList();
      expect(events.single.errorOrNull, isNotNull);
      expect(events.single.errorOrNull, isA<AppFailure>());
    });

    test('subscribe maps an AppFailure thrown while shaping to Err', () async {
      final op = GraphqlOperation<int, String>(
        document: 'subscription Q { name }',
        operationName: 'Q',
        kind: GraphqlOperationKind.subscription,
        decodeData: (data) => BoundaryOk(data['name']! as String),
        encodeVariables: (v) => throw AppFailure.timeout(message: 'shape boom'),
      );
      final client = GraphqlClient(transport: FakeTransport());
      final events = await client
          .subscribe(op, variables: 7, context: ZfaContext.root())
          .toList();
      expect(events.single.errorOrNull, isNotNull);
      expect(events.single.errorOrNull, isA<AppFailure>());
    });

    test('execute maps an AppFailure thrown while decoding to Err', () async {
      final op = _operation(
        decode: (data) => throw AppFailure.timeout(message: 'decode boom'),
      );
      final transport = FakeTransport(
        sendHandler: (request) async => const Ok(
          GraphqlWireResponse(data: <String, Object?>{'name': 'zuraffa'}),
        ),
      );
      final client = GraphqlClient(transport: transport);
      final result = await client.execute(
        op,
        variables: <String, Object?>{'id': 'p1'},
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isNotNull);
      expect(result.errorOrNull, isA<AppFailure>());
    });
  });

  group('GraphqlClient error boundary totality (issue 54)', () {
    test(
      'execute with a throwing AuthTokenInterceptor returns an Err AppFailure',
      () async {
        final client = GraphqlClient(
          transport: FakeTransport(),
          interceptors: <ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>>[
            AuthTokenInterceptor(
              token: () async => throw Exception('vault down'),
            ),
          ],
        );
        final result = await client.execute(
          _operation(),
          context: ZfaContext.root(),
        );
        expect(result.isErr, isTrue);
        expect(result.errorOrNull, isA<AppFailure>());
      },
    );

    test(
      'execute with a throwing interceptor returns Err(UnexpectedFailure)',
      () async {
        final client = GraphqlClient(
          transport: FakeTransport(),
          interceptors: <ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>>[
            _ThrowingInterceptor(),
          ],
        );
        final result = await client.execute(
          _operation(),
          context: ZfaContext.root(),
        );
        expect(result.errorOrNull, isA<UnexpectedFailure>());
      },
    );

    test(
      'execute with a transport that throws returns Err(UnexpectedFailure)',
      () async {
        final client = GraphqlClient(
          transport: FakeTransport(
            sendHandler: (request) async => throw StateError('boom'),
          ),
        );
        final result = await client.execute(
          _operation(),
          context: ZfaContext.root(),
        );
        expect(result.errorOrNull, isA<UnexpectedFailure>());
      },
    );

    test(
      'execute with an aborted encode returns Err(CancelledFailure)',
      () async {
        final op = GraphqlOperation<int, String>(
          document: 'query Q { name }',
          decodeData: (data) => const BoundaryOk('x'),
          encodeVariables: (v) => throw const ZfaContextAbortedException(
            CancelledFailure(message: 'stop'),
          ),
        );
        final client = GraphqlClient(transport: FakeTransport());
        final result = await client.execute(
          op,
          variables: 7,
          context: ZfaContext.root(),
        );
        expect(result.errorOrNull, isA<CancelledFailure>());
        expect(result.errorOrNull!.message, 'stop');
      },
    );

    test(
      'subscribe with an aborted interceptor yields Err(TimeoutFailure)',
      () async {
        final client = GraphqlClient(
          transport: FakeTransport(),
          interceptors: <ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>>[
            _AbortingInterceptor(),
          ],
        );
        final events = await client
            .subscribe(
              _operation(kind: GraphqlOperationKind.subscription),
              context: ZfaContext.root(),
            )
            .toList();
        expect(events.single.errorOrNull, isA<TimeoutFailure>());
        expect(events.single.errorOrNull!.message, 'slow');
      },
    );

    test(
      'subscribe with a transport stream error yields one Err and closes',
      () async {
        final client = GraphqlClient(
          transport: FakeTransport(
            subscribeHandler: (request) =>
                Stream.error(StateError('stream boom')),
          ),
        );
        final events = await client
            .subscribe(
              _operation(kind: GraphqlOperationKind.subscription),
              context: ZfaContext.root(),
            )
            .toList();
        expect(events, hasLength(1));
        expect(events.single.errorOrNull, isA<UnexpectedFailure>());
      },
    );
  });
}

final class _ThrowingInterceptor extends GraphqlInterceptor {
  @override
  Future<GraphqlRequest> interceptRequest(
    GraphqlRequest request,
    ZfaContext context,
  ) async {
    throw StateError('cannot shape');
  }
}

final class _AbortingInterceptor extends GraphqlInterceptor {
  @override
  Future<GraphqlRequest> interceptRequest(
    GraphqlRequest request,
    ZfaContext context,
  ) async {
    throw const ZfaContextAbortedException(TimeoutFailure(message: 'slow'));
  }
}
