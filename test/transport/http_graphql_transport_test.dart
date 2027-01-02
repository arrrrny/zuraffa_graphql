import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:test/test.dart';
import 'package:zuraffa_core/zuraffa_core.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

final Uri _endpoint = Uri.parse('https://api.example.com/graphql');

final class _FakeHttpClient extends http.BaseClient {
  _FakeHttpClient(this.handler);

  final Future<http.StreamedResponse> Function(http.BaseRequest request)
  handler;
  final List<http.BaseRequest> requests = <http.BaseRequest>[];
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    requests.add(request);
    return handler(request);
  }

  @override
  void close() {
    closed = true;
  }
}

http.StreamedResponse _jsonResponse(
  Object? body, {
  int status = 200,
  Map<String, String> headers = const <String, String>{},
}) {
  return http.StreamedResponse(
    Stream<List<int>>.value(utf8.encode(jsonEncode(body))),
    status,
    headers: headers,
    request: http.Request('POST', _endpoint),
  );
}

http.StreamedResponse _rawResponse(String body, {int status = 200}) {
  return http.StreamedResponse(
    Stream<List<int>>.value(utf8.encode(body)),
    status,
    request: http.Request('POST', _endpoint),
  );
}

/// A clock whose `now` never moves past a fixed instant, but whose deadline
/// timer can be fired on demand.
///
/// This reproduces the race window the coverage job hit: the deadline timer
/// fires (completing the abort trigger) while the clock still reads as not
/// expired, so `context.abortFailure` is `null` and the transport must still
/// report a timeout — not a cancellation — from the `deadlineElapsed` flag.
/// `ZfaVirtualClock` cannot express this: firing its deadline timer always
/// advances `now` to the deadline, which `isExpired` counts as expired.
final class _FakeDeadlineClock implements ZfaClock {
  _FakeDeadlineClock(this._now);

  final DateTime _now;
  void Function()? _deadlineCallback;

  @override
  DateTime get now => _now;

  @override
  int get nowMillis => _now.millisecondsSinceEpoch;

  @override
  Future<void> sleep(Duration by) => Future<void>.delayed(by);

  @override
  Timer createTimer(Duration by, void Function() callback) {
    _deadlineCallback = callback; // armed; fired manually via fireDeadline()
    return Timer(
      Duration.zero,
      () {},
    ); // inert placeholder, never calls callback
  }

  /// Fires the armed deadline timer without advancing `now` past the deadline.
  void fireDeadline() {
    _deadlineCallback?.call();
    _deadlineCallback = null;
  }
}

void main() {
  group('HttpGraphqlTransport.send', () {
    test('posts the GraphQL payload and returns the wire response', () async {
      final client = _FakeHttpClient(
        (request) async => _jsonResponse(
          <String, Object?>{
            'data': <String, Object?>{'name': 'zuraffa'},
            'errors': <Object?>[
              <String, Object?>{'message': 'partial'},
            ],
            'extensions': <String, Object?>{'cost': 2},
          },
          headers: <String, String>{'vendure-auth-token': 'rotated'},
        ),
      );
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
        defaultHeaders: <String, String>{'x-default': '1'},
      );

      final result = await transport.send(
        const GraphqlRequest(
          document: 'query Q(\$id: ID!) { product(id: \$id) { name } }',
          operationName: 'Q',
          variables: <String, Object?>{'id': 'p1'},
          headers: <String, String>{'x-call': '2'},
        ),
        context: ZfaContext.root(),
      );

      final wire = result.valueOrNull!;
      expect(wire.data, <String, Object?>{'name': 'zuraffa'});
      expect(wire.errors.single.message, 'partial');
      expect(wire.extensions, <String, Object?>{'cost': 2});
      expect(wire.headers['vendure-auth-token'], 'rotated');
      expect(wire.statusCode, 200);

      final sent = client.requests.single;
      expect(sent.method, 'POST');
      expect(sent.url, _endpoint);
      expect(sent.headers['x-default'], '1');
      expect(sent.headers['x-call'], '2');
      expect(sent.headers['content-type'], startsWith('application/json'));
      final body = jsonDecode((sent as http.Request).body) as Map;
      expect(body['query'], contains('product'));
      expect(body['operationName'], 'Q');
      expect(body['variables'], <String, Object?>{'id': 'p1'});

      await transport.close();
    });

    test('tolerates unknown top-level keys in the response', () async {
      final client = _FakeHttpClient(
        (request) async => _jsonResponse(<String, Object?>{
          'data': <String, Object?>{'name': 'x'},
          'hasNext': true,
          'incremental': <Object?>[],
        }),
      );
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
      );

      final result = await transport.send(
        const GraphqlRequest(document: 'query { name }'),
        context: ZfaContext.root(),
      );

      expect(result.valueOrNull!.data, <String, Object?>{'name': 'x'});
      await transport.close();
    });

    test('keeps a malformed error entry as a placeholder', () async {
      final client = _FakeHttpClient(
        (request) async => _jsonResponse(<String, Object?>{
          'data': <String, Object?>{'x': 1},
          'errors': <Object?>[
            <String, Object?>{'message': 'ok'},
            <String, Object?>{'message': 'bad', 'locations': 'oops'},
            'not-a-map',
            <String, Object?>{
              'message': 'jwt expired',
              'path': 'user',
              'extensions': <String, Object?>{'code': 'UNAUTHENTICATED'},
            },
          ],
        }),
      );
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
      );

      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );

      final wire = result.valueOrNull!;
      expect(wire.data, <String, Object?>{'x': 1});
      expect(wire.errors, hasLength(4));
      expect(wire.errors.first.message, 'ok');
      expect(wire.errors[1].message, contains('Malformed GraphQL error'));
      expect(wire.errors[2].message, contains('Malformed GraphQL error'));
      expect(wire.errors[3].message, 'jwt expired');
      expect(wire.errors[3].code, 'UNAUTHENTICATED');
      expect(wire.errors[3].path, isEmpty);
      expect(
        GraphqlFailureMapper.fromGraphqlErrors([wire.errors[3]]),
        isA<UnauthenticatedFailure>(),
      );
      await transport.close();
    });

    test('keeps extensions.code when the message is mistyped', () async {
      final client = _FakeHttpClient(
        (request) async => _jsonResponse(<String, Object?>{
          'data': <String, Object?>{'x': 1},
          'errors': <Object?>[
            <String, Object?>{
              'message': 42,
              'extensions': <String, Object?>{'code': 'X'},
            },
          ],
        }),
      );
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
      );

      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );

      final wire = result.valueOrNull!;
      expect(wire.errors, hasLength(1));
      expect(wire.errors[0].message, contains('Malformed GraphQL error'));
      expect(wire.errors[0].code, 'X');
      await transport.close();
    });

    test('a non-2xx status becomes a typed failure', () async {
      var calls = 0;
      final client = _FakeHttpClient((request) async {
        calls++;
        // A non-2xx answer is never retried when APQ is off. Throwing on a
        // retry keeps that mutant a fast red: a retry loop runs only on
        // microtasks, so it would starve the event loop and hang the suite
        // instead of failing it.
        if (calls > 1) throw StateError('a non-2xx response was retried');
        return _jsonResponse(
          <String, Object?>{
            'errors': <Object?>[
              <String, Object?>{'message': 'slow down'},
            ],
          },
          status: 429,
          headers: <String, String>{'retry-after': '3'},
        );
      });
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isA<RateLimitFailure>());
      expect(
        (result.errorOrNull! as RateLimitFailure).retryAfter,
        const Duration(seconds: 3),
      );
      expect(calls, 1);
      await transport.close();
    });

    test('a malformed JSON body is a protocol failure', () async {
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: _FakeHttpClient((request) async => _rawResponse('{not json')),
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      final failure = result.errorOrNull! as NetworkFailure;
      expect(failure.reason, NetworkFailureReason.protocol);
      expect(failure.message, contains('Malformed GraphQL response'));
      // The status is kept even when the body cannot be decoded.
      expect(failure.statusCode, 200);
      await transport.close();
    });

    test('a non-object JSON body is a protocol failure', () async {
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: _FakeHttpClient((request) async => _rawResponse('[]')),
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      final failure = result.errorOrNull! as NetworkFailure;
      expect(failure.reason, NetworkFailureReason.protocol);
      expect(failure.statusCode, 200);
      await transport.close();
    });

    test(
      'a wire that fails the strict boundary is a protocol failure',
      () async {
        final transport = HttpGraphqlTransport(
          endpoint: _endpoint,
          client: _FakeHttpClient(
            (request) async =>
                _jsonResponse(<String, Object?>{'data': <Object?>[]}),
          ),
        );
        final result = await transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(),
        );
        final failure = result.errorOrNull! as NetworkFailure;
        expect(failure.reason, NetworkFailureReason.protocol);
        expect(failure.message, contains('GraphqlWireResponse'));
        expect(failure.statusCode, 200);
        await transport.close();
      },
    );

    test('a 3xx status is an HTTP failure, never a decoded body', () async {
      var calls = 0;
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: _FakeHttpClient((request) async {
          calls++;
          if (calls > 1) throw StateError('a 3xx response was retried');
          return _jsonResponse(<String, Object?>{
            'data': <String, Object?>{'x': 1},
          }, status: 300);
        }),
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      final failure = result.errorOrNull! as NetworkFailure;
      expect(failure.statusCode, 300);
      expect(calls, 1);
      await transport.close();
    });

    test('an informational 1xx status is an HTTP failure', () async {
      var calls = 0;
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: _FakeHttpClient((request) async {
          calls++;
          if (calls > 1) throw StateError('a 1xx response was retried');
          return _jsonResponse(<String, Object?>{
            'data': <String, Object?>{'x': 1},
          }, status: 199);
        }),
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      final failure = result.errorOrNull! as NetworkFailure;
      expect(failure.statusCode, 199);
      expect(calls, 1);
      await transport.close();
    });

    test('a client exception is normalized', () async {
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: _FakeHttpClient(
          (request) async => throw http.ClientException('offline', _endpoint),
        ),
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isA<NetworkFailure>());
      await transport.close();
    });

    test('an already-cancelled context never touches the client', () async {
      final client = _FakeHttpClient((request) async => _jsonResponse(null));
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
      );
      final token = CancellationToken()..cancel('operator');
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(cancellation: token),
      );
      expect(result.errorOrNull, isA<CancelledFailure>());
      expect(client.requests, isEmpty);
      await transport.close();
    });

    test('an in-flight cancellation aborts the request', () async {
      final token = CancellationToken();
      final client = _FakeHttpClient((request) async {
        final trigger = (request as http.Abortable).abortTrigger;
        await trigger;
        throw http.RequestAbortedException(request.url);
      });
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(cancellation: token),
      );
      token.cancel('operator');
      final result = await future;
      expect(result.errorOrNull, isA<CancelledFailure>());
      await transport.close();
    });

    test('an elapsed deadline fails before sending', () async {
      final client = _FakeHttpClient((request) async => _jsonResponse(null));
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(
          deadline: DateTime.now().subtract(const Duration(seconds: 1)),
        ),
      );
      expect(result.errorOrNull, isA<TimeoutFailure>());
      expect(client.requests, isEmpty);
      await transport.close();
    });

    test('a deadline that elapses in flight aborts the request', () async {
      // Deterministic: the deadline timer runs on the CONTEXT clock, so
      // advancing the virtual clock fires it with no real time passing. A
      // real 50ms deadline races the abort propagation and intermittently
      // surfaces CancelledFailure before the deadline is attributed
      // (the coverage job under load). The virtual clock makes the
      // abort->TimeoutFailure attribution deterministic; the virtual-clock
      // regression test for #58 covers the same seam independently.
      final clock = ZfaVirtualClock(1);
      final client = _FakeHttpClient((request) async {
        final trigger = (request as http.Abortable).abortTrigger;
        await trigger;
        throw http.RequestAbortedException(request.url);
      });
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(
          clock: clock,
          deadline: clock.now.add(const Duration(seconds: 1)),
        ),
      );
      try {
        clock.advance(const Duration(seconds: 1));
        final result = await future.timeout(const Duration(milliseconds: 250));
        expect(result.errorOrNull, isA<TimeoutFailure>());
      } finally {
        await transport.close();
      }
    });

    test(
      'a deadline fires on the context clock without real time passing',
      () async {
        // The deadline timer runs on the CONTEXT clock, so advancing the
        // virtual clock fires it with no real time passing. The guard is
        // deliberately shorter than the deadline's real duration: the unfixed
        // code arms a real 1s timer, so a generous guard would still pass
        // there and hide the defect.
        final clock = ZfaVirtualClock(1);
        final client = _FakeHttpClient((request) async {
          final trigger = (request as http.Abortable).abortTrigger;
          await trigger;
          throw http.RequestAbortedException(request.url);
        });
        final transport = HttpGraphqlTransport(
          endpoint: _endpoint,
          client: client,
        );
        final future = transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(
            clock: clock,
            deadline: clock.now.add(const Duration(seconds: 1)),
          ),
        );
        try {
          clock.advance(const Duration(seconds: 1));
          final result = await future.timeout(
            const Duration(milliseconds: 250),
          );
          expect(result.errorOrNull, isA<TimeoutFailure>());
        } finally {
          await transport.close();
        }
      },
    );

    test('an in-flight deadline elapse times out even when the catch reads the clock as not expired', () async {
      // Regression for the coverage-job flake: the deadline timer fires and
      // completes the abort trigger, but the catch can read the clock before
      // it shows the deadline passed, leaving abortFailure null. Without the
      // deadlineElapsed flag that window surfaces as a cancellation.
      final now = DateTime.now();
      final clock = _FakeDeadlineClock(now);
      final client = _FakeHttpClient((request) async {
        final trigger = (request as http.Abortable).abortTrigger;
        await trigger;
        throw http.RequestAbortedException(request.url);
      });
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(
          clock: clock,
          deadline: now.add(const Duration(seconds: 1)),
        ),
      );
      // The deadline timer is armed synchronously inside send; fire it
      // without advancing `now` past the deadline, so the catch sees
      // abortFailure null and must still report a timeout.
      clock.fireDeadline();
      final result = await future.timeout(const Duration(milliseconds: 250));
      expect(result.errorOrNull, isA<TimeoutFailure>());
      await transport.close();
    });

    test(
      'a context that goes dead while the body streams drops the answer',
      () async {
        final token = CancellationToken();
        final client = _FakeHttpClient((request) async {
          // The headers arrive, then the context dies while the body streams.
          token.cancel('operator');
          return _jsonResponse(<String, Object?>{'data': <String, Object?>{}});
        });

        final transport = HttpGraphqlTransport(
          endpoint: _endpoint,
          client: client,
        );
        final result = await transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(cancellation: token),
        );
        expect(result.errorOrNull, isA<CancelledFailure>());
        await transport.close();
      },
    );

    test(
      'a client-side abort without a context abort is a cancellation',
      () async {
        final transport = HttpGraphqlTransport(
          endpoint: _endpoint,
          client: _FakeHttpClient(
            (request) async => throw http.RequestAbortedException(request.url),
          ),
        );
        final result = await transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(),
        );
        expect(result.errorOrNull, isA<CancelledFailure>());
        await transport.close();
      },
    );

    test('a raw error after a context abort reports the abort', () async {
      final token = CancellationToken();
      final client = _FakeHttpClient((request) async {
        final trigger = (request as http.Abortable).abortTrigger;
        await trigger;
        throw StateError('after abort');
      });
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
      );
      final future = transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(cancellation: token),
      );
      token.cancel('operator');
      expect((await future).errorOrNull, isA<CancelledFailure>());
      await transport.close();
    });
  });

  group('HttpGraphqlTransport APQ', () {
    test('sends the hash first, then the document on not-found', () async {
      final bodies = <Map<String, Object?>>[];
      final client = _FakeHttpClient((request) async {
        final body = jsonDecode((request as http.Request).body) as Map;
        bodies.add(body.cast<String, Object?>());
        if (!body.containsKey('query')) {
          return _jsonResponse(<String, Object?>{
            'errors': <Object?>[
              <String, Object?>{
                'message': 'PersistedQueryNotFound',
                'extensions': <String, Object?>{
                  'code': 'PERSISTED_QUERY_NOT_FOUND',
                },
              },
            ],
          });
        }
        return _jsonResponse(<String, Object?>{
          'data': <String, Object?>{'ok': true},
        });
      });
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
        persistedQueries: true,
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { ok }'),
        context: ZfaContext.root(),
      );
      expect(result.valueOrNull!.data, <String, Object?>{'ok': true});
      expect(bodies, hasLength(2));
      expect(bodies[0].containsKey('query'), isFalse);
      final extension = bodies[0]['extensions']! as Map;
      expect(
        (extension['persistedQuery']! as Map)['sha256Hash'],
        hasLength(64),
      );
      expect(bodies[1]['query'], 'query { ok }');
      await transport.close();
    });

    test('a supported hash is a single request', () async {
      final client = _FakeHttpClient(
        (request) async => _jsonResponse(<String, Object?>{
          'data': <String, Object?>{'x': 1},
        }),
      );
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
        persistedQueries: true,
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      expect(result.isOk, isTrue);
      expect(client.requests, hasLength(1));
      await transport.close();
    });

    test('PERSISTED_QUERY_NOT_SUPPORTED also retries', () async {
      var calls = 0;
      final client = _FakeHttpClient((request) async {
        calls++;
        if (calls == 1) {
          return _jsonResponse(<String, Object?>{
            'errors': <Object?>[
              <String, Object?>{
                'message': 'unsupported',
                'extensions': <String, Object?>{
                  'code': 'PERSISTED_QUERY_NOT_SUPPORTED',
                },
              },
            ],
          });
        }
        return _jsonResponse(<String, Object?>{'data': <String, Object?>{}});
      });
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
        persistedQueries: true,
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      expect(result.isOk, isTrue);
      expect(calls, 2);
      await transport.close();
    });

    test('a different error does not retry', () async {
      var calls = 0;
      final client = _FakeHttpClient((request) async {
        calls++;
        return _jsonResponse(<String, Object?>{
          'errors': <Object?>[
            <String, Object?>{'message': 'bad input'},
          ],
        });
      });
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
        persistedQueries: true,
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      expect(result.isOk, isTrue);
      expect(result.valueOrNull!.hasErrors, isTrue);
      expect(calls, 1);
      await transport.close();
    });

    test('retries the document when a 400 carries not-found', () async {
      final bodies = <Map<String, Object?>>[];
      final client = _FakeHttpClient((request) async {
        final body = (jsonDecode((request as http.Request).body) as Map)
            .cast<String, Object?>();
        bodies.add(body);
        if (!body.containsKey('query')) {
          return _jsonResponse(<String, Object?>{
            'errors': <Object?>[
              <String, Object?>{
                'message': 'PersistedQueryNotFound',
                'extensions': <String, Object?>{
                  'code': 'PERSISTED_QUERY_NOT_FOUND',
                },
              },
            ],
          }, status: 400);
        }
        return _jsonResponse(<String, Object?>{
          'data': <String, Object?>{'ok': true},
        });
      });
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
        persistedQueries: true,
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { ok }'),
        context: ZfaContext.root(),
      );
      expect(result.valueOrNull!.data, <String, Object?>{'ok': true});
      expect(bodies, hasLength(2));
      expect(bodies[0].containsKey('query'), isFalse);
      expect(bodies[1]['query'], 'query { ok }');
      await transport.close();
    });

    test('retries the document when a 400 carries not-supported', () async {
      var calls = 0;
      final client = _FakeHttpClient((request) async {
        calls++;
        if (calls == 1) {
          return _jsonResponse(<String, Object?>{
            'errors': <Object?>[
              <String, Object?>{
                'message': 'unsupported',
                'extensions': <String, Object?>{
                  'code': 'PERSISTED_QUERY_NOT_SUPPORTED',
                },
              },
            ],
          }, status: 400);
        }
        return _jsonResponse(<String, Object?>{'data': <String, Object?>{}});
      });
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
        persistedQueries: true,
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      expect(result.isOk, isTrue);
      expect(calls, 2);
      await transport.close();
    });

    test('a 400 with another error does not retry', () async {
      var calls = 0;
      final client = _FakeHttpClient((request) async {
        calls++;
        // A retry of this non-retryable answer would recurse forever; fail
        // the mutant fast instead of hanging the whole suite.
        if (calls > 1) throw StateError('a non-retryable 400 was retried');
        return _jsonResponse(<String, Object?>{
          'errors': <Object?>[
            <String, Object?>{'message': 'bad input'},
          ],
        }, status: 400);
      });
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
        persistedQueries: true,
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      // #17: a plain 4xx is a non-retryable client error, not a network
      // failure - the mapper refines it to UnexpectedFailure.
      final failure = result.errorOrNull;
      expect(failure, isA<UnexpectedFailure>());
      expect(failure!.isRetryable, isFalse);
      expect(calls, 1);
      await transport.close();
    });
  });

  group('HttpGraphqlTransport headers', () {
    test('normalizes outbound header names to one case', () async {
      late http.BaseRequest captured;
      final client = _FakeHttpClient((request) async {
        captured = request;
        return _jsonResponse(<String, Object?>{'data': <String, Object?>{}});
      });
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
        defaultHeaders: <String, String>{
          'Content-Type': 'text/plain',
          'Authorization': 'Bearer default',
          'X-Mixed': '1',
        },
      );
      await transport.send(
        const GraphqlRequest(
          document: 'query { x }',
          headers: <String, String>{
            'content-type': 'application/graphql',
            'authorization': 'Bearer call',
          },
        ),
        context: ZfaContext.root(),
      );
      final keys = captured.headers.keys.toList();
      for (final key in keys) {
        expect(
          key,
          key.toLowerCase(),
          reason: 'header $key must be normalized',
        );
      }
      expect(
        keys.where((key) => key.toLowerCase() == 'content-type'),
        hasLength(1),
      );
      expect(
        keys.where((key) => key.toLowerCase() == 'authorization'),
        hasLength(1),
      );
      // The transport's JSON content type wins over a caller-supplied one.
      expect(captured.headers['content-type'], startsWith('application/json'));
      // The request's authorization wins over the default one.
      expect(captured.headers['authorization'], 'Bearer call');
      await transport.close();
    });
  });

  group('HttpGraphqlTransport uploads', () {
    test('builds a GraphQL multipart request', () async {
      late http.MultipartRequest captured;
      final client = _FakeHttpClient((request) async {
        captured = request as http.MultipartRequest;
        return _jsonResponse(<String, Object?>{'data': <String, Object?>{}});
      });
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: client,
      );
      final result = await transport.send(
        const GraphqlRequest(
          document: 'mutation (\$file: Upload!) { upload(file: \$file) }',
          variables: <String, Object?>{'file': null},
          uploads: <GraphqlUpload>[
            GraphqlUpload(
              path: 'variables.file',
              bytes: <int>[1, 2, 3],
              filename: 'avatar.png',
            ),
          ],
        ),
        context: ZfaContext.root(),
      );
      expect(result.isOk, isTrue);
      expect(captured.fields['operations'], contains('"file":null'));
      expect(jsonDecode(captured.fields['map']!), <String, Object?>{
        '0': <String>['variables.file'],
      });
      expect(captured.files.single.field, '0');
      expect(captured.files.single.filename, 'avatar.png');
      await transport.close();
    });
  });

  group('HttpGraphqlTransport lifecycle', () {
    test('closes only a client it created', () async {
      final injected = _FakeHttpClient((request) async => _jsonResponse(null));
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: injected,
      );
      await transport.close();
      expect(injected.closed, isFalse);
      expect(transport.isClosed, isTrue);
    });

    test('owns and closes its own client', () async {
      final transport = HttpGraphqlTransport(endpoint: _endpoint);
      await transport.close();
      expect(transport.isClosed, isTrue);
    });

    test(
      'close is idempotent and send after close is a typed failure',
      () async {
        final injected = _FakeHttpClient(
          (request) async => _jsonResponse(null),
        );
        final transport = HttpGraphqlTransport(
          endpoint: _endpoint,
          client: injected,
        );
        await transport.close();
        await transport.close();
        final result = await transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(),
        );
        expect(result.errorOrNull, isA<UnexpectedFailure>());
        expect(injected.requests, isEmpty);
      },
    );

    test('subscriptions are not supported over HTTP', () async {
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: _FakeHttpClient((request) async => _jsonResponse(null)),
      );
      final events = await transport
          .subscribe(
            const GraphqlRequest(document: 'subscription { x }'),
            context: ZfaContext.root(),
          )
          .toList();
      expect(events, hasLength(1));
      expect(events.single.errorOrNull, isA<UnexpectedFailure>());
      await transport.close();
    });
  });

  group('HttpGraphqlTransport body limits', () {
    test('a large error body is summarized in the failure message', () async {
      // 2000 bytes of an upstream error page: the failure message must not
      // carry the whole body (issue #71).
      final body = 'X' * 2000;
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: _FakeHttpClient(
          (request) async => _rawResponse(body, status: 502),
        ),
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      final failure = result.errorOrNull! as NetworkFailure;
      expect(failure.message.length, lessThanOrEqualTo(600));
      expect(failure.message, endsWith('bytes)'));
      await transport.close();
    });

    test('a body over maxResponseBytes is a protocol failure', () async {
      // Three 10-byte chunks: 30 bytes total, past a 16-byte cap. The read
      // must abort at the cap and cancel the stream subscription (issue #71).
      var cancelled = false;
      final controller = StreamController<List<int>>(
        onCancel: () async => cancelled = true,
      );
      final response = http.StreamedResponse(
        controller.stream,
        200,
        request: http.Request('POST', _endpoint),
      );
      final feeder = Future<void>.delayed(Duration.zero, () {
        controller.add(utf8.encode('0123456789'));
        controller.add(utf8.encode('abcdefghij'));
        controller.add(utf8.encode('klmnopqrst'));
      });
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: _FakeHttpClient((request) async => response),
        maxResponseBytes: 16,
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      await feeder;
      await pumpEventQueue();
      final failure = result.errorOrNull! as NetworkFailure;
      expect(failure.reason, NetworkFailureReason.protocol);
      expect(failure.message, contains('exceeded 16 bytes'));
      expect(cancelled, isTrue);
      await transport.close();
      await controller.close();
    });

    test(
      'the body is parsed once: a 502 keeps valid and malformed errors',
      () async {
        // One malformed and one valid entry in the same errors array: both must
        // survive the non-2xx path, proving the single decoded body feeds the
        // mapper identically to the old double parse (issue #71).
        final transport = HttpGraphqlTransport(
          endpoint: _endpoint,
          client: _FakeHttpClient(
            (request) async => _rawResponse(
              '{"errors":[{"message":"valid one"},"not-a-map"]}',
              status: 502,
            ),
          ),
        );
        final result = await transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(),
        );
        final failure = result.errorOrNull! as NetworkFailure;
        expect(failure.message, contains('valid one'));
        expect(failure.message, contains('Malformed GraphQL error'));
        await transport.close();
      },
    );
  });

  group('HttpGraphqlTransport typed-clause coverage (abort variants)', () {
    test('an AppFailure from the client maps when not aborted', () async {
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: _FakeHttpClient(
          (request) async => throw AppFailure.timeout(message: 'boom'),
        ),
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isA<AppFailure>());
      await transport.close();
    });

    test(
      'an AppFailure from the client maps to the abort when aborted in flight',
      () async {
        final token = CancellationToken();
        final client = _FakeHttpClient((request) async {
          final trigger = (request as http.Abortable).abortTrigger;
          await trigger;
          throw AppFailure.timeout(message: 'boom');
        });
        final transport = HttpGraphqlTransport(
          endpoint: _endpoint,
          client: client,
        );
        final future = transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(cancellation: token),
        );
        token.cancel('operator');
        final result = await future;
        expect(result.errorOrNull, isA<AppFailure>());
        await transport.close();
      },
    );

    test(
      'an Exception from the client maps to the abort when aborted in flight',
      () async {
        final token = CancellationToken();
        final client = _FakeHttpClient((request) async {
          final trigger = (request as http.Abortable).abortTrigger;
          await trigger;
          throw Exception('boom');
        });
        final transport = HttpGraphqlTransport(
          endpoint: _endpoint,
          client: client,
        );
        final future = transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(cancellation: token),
        );
        token.cancel('operator');
        final result = await future;
        expect(result.errorOrNull, isA<AppFailure>());
        await transport.close();
      },
    );

    test(
      'an Error from the client maps to the abort when aborted in flight',
      () async {
        final token = CancellationToken();
        final client = _FakeHttpClient((request) async {
          final trigger = (request as http.Abortable).abortTrigger;
          await trigger;
          throw StateError('boom');
        });
        final transport = HttpGraphqlTransport(
          endpoint: _endpoint,
          client: client,
        );
        final future = transport.send(
          const GraphqlRequest(document: 'query { x }'),
          context: ZfaContext.root(cancellation: token),
        );
        token.cancel('operator');
        final result = await future;
        expect(result.errorOrNull, isA<AppFailure>());
        await transport.close();
      },
    );

    test('an Error from the client maps when not aborted', () async {
      final transport = HttpGraphqlTransport(
        endpoint: _endpoint,
        client: _FakeHttpClient((request) async => throw StateError('boom')),
      );
      final result = await transport.send(
        const GraphqlRequest(document: 'query { x }'),
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isA<AppFailure>());
      await transport.close();
    });
  });
}
