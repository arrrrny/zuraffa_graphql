import 'dart:async';

import 'package:test/test.dart';
import 'package:zuraffa_core/zuraffa_core.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

const GraphqlRequest _request = GraphqlRequest(
  document: 'query { x }',
  idempotent: true,
);

void main() {
  group('AuthTokenInterceptor', () {
    test('adds the bearer token', () async {
      final interceptor = AuthTokenInterceptor(token: () async => 'secret');
      final shaped = await interceptor.interceptRequest(
        _request,
        ZfaContext.root(),
      );
      expect(shaped.headers['authorization'], 'Bearer secret');
    });

    test('supports a custom header and scheme', () async {
      final interceptor = AuthTokenInterceptor(
        token: () async => 'secret',
        header: 'x-api-key',
        scheme: 'Token',
      );
      final shaped = await interceptor.interceptRequest(
        _request,
        ZfaContext.root(),
      );
      expect(shaped.headers['x-api-key'], 'Token secret');
    });

    test('no token leaves the request unchanged', () async {
      for (final value in <String?>[null, '']) {
        final interceptor = AuthTokenInterceptor(token: () async => value);
        final shaped = await interceptor.interceptRequest(
          _request,
          ZfaContext.root(),
        );
        expect(shaped.headers, isEmpty);
      }
    });

    test('renews once after an authentication failure', () async {
      var renewals = 0;
      var calls = 0;
      final interceptor = AuthTokenInterceptor(
        token: () async => 'token-$calls',
        onUnauthenticated: () async {
          renewals++;
          return true;
        },
      );
      final result = await interceptor.intercept(_request, ZfaContext.root(), (
        request,
        context,
      ) async {
        calls++;
        if (calls == 1) {
          return const Err(UnauthenticatedFailure(message: 'expired'));
        }
        return const Ok(GraphqlWireResponse());
      });
      expect(result.isOk, isTrue);
      expect(renewals, 1);
      expect(calls, 2);
    });

    test('does not retry when renewal is refused', () async {
      var calls = 0;
      final interceptor = AuthTokenInterceptor(
        token: () async => 'token',
        onUnauthenticated: () async => false,
      );
      final result = await interceptor.intercept(_request, ZfaContext.root(), (
        request,
        context,
      ) async {
        calls++;
        return const Err(UnauthenticatedFailure(message: 'expired'));
      });
      expect(result.errorOrNull, isA<UnauthenticatedFailure>());
      expect(calls, 1);
    });

    test('does not retry a different failure', () async {
      var renewals = 0;
      final interceptor = AuthTokenInterceptor(
        token: () async => 'token',
        onUnauthenticated: () async {
          renewals++;
          return true;
        },
      );
      final result = await interceptor.intercept(
        _request,
        ZfaContext.root(),
        (request, context) async =>
            const Err(NotFoundFailure(message: 'missing')),
      );
      expect(result.errorOrNull, isA<NotFoundFailure>());
      expect(renewals, 0);
    });

    test('without a renewal hook the failure passes through', () async {
      final interceptor = AuthTokenInterceptor(token: () async => 'token');
      final result = await interceptor.intercept(
        _request,
        ZfaContext.root(),
        (request, context) async =>
            const Err(UnauthenticatedFailure(message: 'expired')),
      );
      expect(result.errorOrNull, isA<UnauthenticatedFailure>());
    });
  });

  group('HeaderInterceptor', () {
    test('injects computed headers', () async {
      final interceptor = HeaderInterceptor(
        headers: (context) => <String, String>{
          'accept-language': 'en',
          'x-trace': context.traceId,
        },
      );
      final context = ZfaContext.root();
      final shaped = await interceptor.interceptRequest(_request, context);
      expect(shaped.headers['accept-language'], 'en');
      expect(shaped.headers['x-trace'], context.traceId);
    });

    test('an empty map leaves the request unchanged', () async {
      final interceptor = HeaderInterceptor(
        headers: (context) => const <String, String>{},
      );
      final shaped = await interceptor.interceptRequest(
        _request,
        ZfaContext.root(),
      );
      expect(shaped.headers, isEmpty);
    });
  });

  group('IdempotentRetryInterceptor', () {
    test('retries a retryable failure on an idempotent request', () async {
      var calls = 0;
      final interceptor = IdempotentRetryInterceptor(maxAttempts: 3);
      final result = await interceptor.intercept(_request, ZfaContext.root(), (
        request,
        context,
      ) async {
        calls++;
        if (calls < 3) {
          return const Err(NetworkFailure(message: 'reset'));
        }
        return const Ok(GraphqlWireResponse());
      });
      expect(result.isOk, isTrue);
      expect(calls, 3);
    });

    test('never replays a non-idempotent request', () async {
      var calls = 0;
      final interceptor = IdempotentRetryInterceptor(maxAttempts: 3);
      final result = await interceptor.intercept(
        _request.copyWith(idempotent: false),
        ZfaContext.root(),
        (request, context) async {
          calls++;
          return const Err(NetworkFailure(message: 'reset'));
        },
      );
      expect(result.isErr, isTrue);
      expect(calls, 1);
    });

    test('does not retry a non-retryable failure', () async {
      var calls = 0;
      final interceptor = IdempotentRetryInterceptor(maxAttempts: 3);
      await interceptor.intercept(_request, ZfaContext.root(), (
        request,
        context,
      ) async {
        calls++;
        return const Err(NotFoundFailure(message: 'gone'));
      });
      expect(calls, 1);
    });

    test('does not replay an unknown-code protocol failure', () async {
      var calls = 0;
      final interceptor = IdempotentRetryInterceptor(maxAttempts: 3);
      final result = await interceptor.intercept(_request, ZfaContext.root(), (
        request,
        context,
      ) async {
        calls++;
        return Err(
          GraphqlFailureMapper.fromGraphqlErrors(<GraphqlError>[
            const GraphqlError(
              message: 'weird',
              extensions: <String, Object?>{'code': 'WEIRD'},
            ),
          ], statusCode: 200),
        );
      });
      expect(calls, 1);
      final failure = result.errorOrNull!;
      expect(failure, isA<NetworkFailure>());
      expect((failure as NetworkFailure).isRetryable, isFalse);
    });

    test('honors the retryOn narrowing', () async {
      var calls = 0;
      final interceptor = IdempotentRetryInterceptor(
        maxAttempts: 3,
        retryOn: (failure) => failure is TimeoutFailure,
      );
      await interceptor.intercept(_request, ZfaContext.root(), (
        request,
        context,
      ) async {
        calls++;
        return const Err(NetworkFailure(message: 'reset'));
      });
      expect(calls, 1);
    });

    test('stops after maxAttempts and returns the last failure', () async {
      var calls = 0;
      final interceptor = IdempotentRetryInterceptor(maxAttempts: 2);
      final result = await interceptor.intercept(_request, ZfaContext.root(), (
        request,
        context,
      ) async {
        calls++;
        return Err(NetworkFailure(message: 'attempt $calls'));
      });
      expect(calls, 2);
      expect(result.errorOrNull!.message, 'attempt 2');
    });

    test('waits on the supplied clock', () async {
      final clock = ZfaVirtualClock(1);
      final interceptor = IdempotentRetryInterceptor(
        maxAttempts: 3,
        backoff: const Duration(milliseconds: 100),
        clock: clock,
      );
      await interceptor.intercept(
        _request,
        ZfaContext.root(clock: clock),
        (request, context) async => const Err(NetworkFailure(message: 'reset')),
      );
      // attempt 2 waits 200ms, attempt 3 waits 300ms.
      expect(clock.elapsed, const Duration(milliseconds: 500));
    });

    test('clamps the wait to the context deadline', () async {
      final clock = ZfaVirtualClock(1);
      final interceptor = IdempotentRetryInterceptor(
        maxAttempts: 2,
        backoff: const Duration(seconds: 10),
        clock: clock,
      );
      await expectLater(
        interceptor.intercept(
          _request,
          ZfaContext.root(
            clock: clock,
            deadline: clock.now.add(const Duration(milliseconds: 50)),
          ),
          (request, context) async =>
              const Err(NetworkFailure(message: 'reset')),
        ),
        throwsA(isA<ZfaContextAbortedException>()),
      );
      expect(clock.elapsed, const Duration(milliseconds: 50));
    });

    test('defaults are three attempts with a 200ms backoff', () {
      final interceptor = IdempotentRetryInterceptor();
      expect(interceptor.maxAttempts, 3);
      expect(interceptor.backoff, const Duration(milliseconds: 200));
    });

    test('rejects a non-positive attempt budget', () {
      expect(
        () => IdempotentRetryInterceptor(maxAttempts: 0),
        throwsA(
          isA<ArgumentError>()
              .having((error) => error.name, 'name', 'maxAttempts')
              .having(
                (error) => error.message,
                'message',
                'must allow at least one attempt',
              ),
        ),
      );
    });

    test('a single attempt runs the handler once', () async {
      var calls = 0;
      final interceptor = IdempotentRetryInterceptor(maxAttempts: 1);
      await interceptor.intercept(_request, ZfaContext.root(), (
        request,
        context,
      ) async {
        calls++;
        return const Err(NetworkFailure(message: 'reset'));
      });
      expect(calls, 1);
    });

    test('a cancelled context stops the retry loop', () async {
      final token = CancellationToken();
      var calls = 0;
      final interceptor = IdempotentRetryInterceptor(maxAttempts: 3);
      final result = interceptor.intercept(
        _request,
        ZfaContext.root(cancellation: token),
        (request, context) async {
          calls++;
          token.cancel('operator');
          return const Err(NetworkFailure(message: 'reset'));
        },
      );
      await expectLater(result, throwsA(isA<ZfaContextAbortedException>()));
      expect(calls, 1);
    });

    test('rejects a negative backoff', () {
      expect(
        () => IdempotentRetryInterceptor(backoff: const Duration(seconds: -1)),
        throwsA(
          isA<ArgumentError>().having((error) => error.name, 'name', 'backoff'),
        ),
      );
    });

    test('a cancellation during the backoff wait aborts promptly', () async {
      final token = CancellationToken();
      var calls = 0;
      final interceptor = IdempotentRetryInterceptor(
        maxAttempts: 3,
        backoff: const Duration(milliseconds: 300),
      );
      final timer = Timer(
        const Duration(milliseconds: 10),
        () => token.cancel('test'),
      );
      final stopwatch = Stopwatch()..start();
      await expectLater(
        interceptor.intercept(_request, ZfaContext.root(cancellation: token), (
          request,
          context,
        ) async {
          calls++;
          return const Err(NetworkFailure(message: 'reset'));
        }),
        throwsA(isA<ZfaContextAbortedException>()),
      );
      stopwatch.stop();
      timer.cancel();
      expect(calls, 1);
      expect(stopwatch.elapsed, lessThan(const Duration(milliseconds: 250)));
    });
  });

  group('TelemetryInterceptor', () {
    test('reports start then success', () async {
      final events = <String>[];
      final interceptor = TelemetryInterceptor(sink: _RecordingSink(events));
      await interceptor.intercept(
        _request,
        ZfaContext.root(),
        (request, context) async => const Ok(GraphqlWireResponse()),
      );
      expect(events, <String>['start', 'success']);
    });

    test('reports start then failure with the failure', () async {
      final events = <String>[];
      final failures = <AppFailure>[];
      final interceptor = TelemetryInterceptor(
        sink: _RecordingSink(events, failures),
      );
      await interceptor.intercept(
        _request,
        ZfaContext.root(),
        (request, context) async => const Err(NotFoundFailure(message: 'gone')),
      );
      expect(events, <String>['start', 'failure']);
      expect(failures.single, isA<NotFoundFailure>());
    });

    test('a null sink is a no-op', () async {
      const interceptor = TelemetryInterceptor();
      final result = await interceptor.intercept(
        _request,
        ZfaContext.root(),
        (request, context) async => const Ok(GraphqlWireResponse()),
      );
      expect(result.isOk, isTrue);
    });
  });

  test('the base interceptor passes requests and results through', () async {
    const interceptor = _PassThroughInterceptor();
    final shaped = await interceptor.interceptRequest(
      _request,
      ZfaContext.root(),
    );
    expect(shaped, same(_request));
    final result = await interceptor.intercept(
      _request,
      ZfaContext.root(),
      (request, context) async => const Ok(GraphqlWireResponse()),
    );
    expect(result.isOk, isTrue);
  });

  group('GraphqlInterceptorChain', () {
    test('runs the layers outermost first', () async {
      final order = <String>[];
      final chain = GraphqlInterceptorChain(
        interceptors: <ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>>[
          _OrderInterceptor('outer', order),
          _OrderInterceptor('inner', order),
        ],
      );
      await chain.run(
        _request,
        ZfaContext.root(),
        handler: (request, context) async {
          order.add('handler');
          return const Ok(GraphqlWireResponse());
        },
      );
      expect(order, <String>[
        'outer-in',
        'inner-in',
        'handler',
        'inner-out',
        'outer-out',
      ]);
    });

    test('shape applies only GraphqlInterceptor layers, in order', () async {
      final chain = GraphqlInterceptorChain(
        interceptors: <ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>>[
          HeaderInterceptor(
            headers: (context) => const <String, String>{'x-first': '1'},
          ),
          const TelemetryMiddleware<GraphqlRequest, GraphqlWireResponse>(),
          HeaderInterceptor(
            headers: (context) => const <String, String>{'x-second': '2'},
          ),
        ],
      );
      final shaped = await chain.shape(_request, ZfaContext.root());
      expect(shaped.headers, <String, String>{'x-first': '1', 'x-second': '2'});
    });

    test('a mutated interceptor list does not reach later calls', () async {
      final list = <ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>>[
        HeaderInterceptor(
          headers: (context) => const <String, String>{'x-original': '1'},
        ),
      ];
      final chain = GraphqlInterceptorChain(interceptors: list);
      list.add(
        HeaderInterceptor(
          headers: (context) => const <String, String>{'x-mutated': '1'},
        ),
      );

      final shaped = await chain.shape(_request, ZfaContext.root());
      expect(shaped.headers.containsKey('x-mutated'), isFalse);
      expect(shaped.headers['x-original'], '1');

      GraphqlRequest? seen;
      await chain.run(
        _request,
        ZfaContext.root(),
        handler: (request, context) async {
          seen = request;
          return const Ok(GraphqlWireResponse());
        },
      );
      expect(seen, isNotNull);
      expect(seen!.headers.containsKey('x-mutated'), isFalse);
      expect(seen!.headers['x-original'], '1');
    });

    test('a cancellation during the backoff wait surfaces as Err(CancelledFailure)', () async {
      final token = CancellationToken();
      var calls = 0;
      final chain = GraphqlInterceptorChain(
        interceptors: [
          IdempotentRetryInterceptor(
            maxAttempts: 3,
            backoff: const Duration(milliseconds: 300),
          ),
        ],
      );
      final timer = Timer(
        const Duration(milliseconds: 10),
        () => token.cancel('test'),
      );
      final stopwatch = Stopwatch()..start();
      final result = await chain.run(
        _request,
        ZfaContext.root(cancellation: token),
        handler: (request, context) async {
          calls++;
          return const Err(NetworkFailure(message: 'reset'));
        },
      );
      stopwatch.stop();
      timer.cancel();
      expect(result.isErr, isTrue);
      expect(result.errorOrNull, isA<CancelledFailure>());
      expect(calls, 1);
      expect(stopwatch.elapsed, lessThan(const Duration(milliseconds: 250)));
    });
  });
}

final class _RecordingSink implements GraphqlTelemetrySink {
  _RecordingSink(this.events, [this.failures = const <AppFailure>[]]);

  final List<String> events;
  final List<AppFailure> failures;

  @override
  void onEvent(
    GraphqlTelemetryEvent event,
    GraphqlRequest request,
    ZfaContext context, {
    AppFailure? failure,
  }) {
    events.add(event.name);
    if (failure != null) failures.add(failure);
  }
}

final class _OrderInterceptor extends GraphqlInterceptor {
  _OrderInterceptor(this.name, this.order);

  final String name;
  final List<String> order;

  @override
  Future<Result<GraphqlWireResponse, AppFailure>> intercept(
    GraphqlRequest input,
    ZfaContext context,
    ZfaNext<GraphqlRequest, GraphqlWireResponse> next,
  ) async {
    order.add('$name-in');
    final result = await next(input, context);
    order.add('$name-out');
    return result;
  }
}

final class _PassThroughInterceptor extends GraphqlInterceptor {
  const _PassThroughInterceptor();
}
