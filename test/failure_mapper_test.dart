import 'dart:async';

import 'package:test/test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:zuraffa_core/zuraffa_core.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

/// Formats [at] as an RFC 7231 `IMF-fixdate`, e.g. `Sun, 06 Nov 1994 08:49:37
/// GMT` - the format a real HTTP server sends in `Retry-After`.
String _imfFixdate(DateTime at) {
  const weekdays = <String>['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = <String>[
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final utc = at.toUtc();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${weekdays[utc.weekday - 1]}, ${two(utc.day)} '
      '${months[utc.month - 1]} ${utc.year} ${two(utc.hour)}:${two(utc.minute)}:'
      '${two(utc.second)} GMT';
}

/// Formats [at] as an RFC 850 date, e.g. `Sunday, 06-Nov-94 08:49:37 GMT`.
String _rfc850(DateTime at) {
  const weekdays = <String>[
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  const months = <String>[
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final utc = at.toUtc();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${weekdays[utc.weekday - 1]}, ${two(utc.day)}-'
      '${months[utc.month - 1]}-${two(utc.year % 100)} ${two(utc.hour)}:'
      '${two(utc.minute)}:${two(utc.second)} GMT';
}

/// Formats [at] as an asctime date, e.g. `Sun Nov  6 08:49:37 1994`.
String _asctime(DateTime at) {
  const weekdays = <String>['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = <String>[
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final utc = at.toUtc();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${weekdays[utc.weekday - 1]} ${months[utc.month - 1]} '
      '${two(utc.day)} ${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)} '
      '${utc.year}';
}

void main() {
  group('GraphqlFailureMapper.fromHttpStatus', () {
    final requestUri = Uri.parse('https://api.example.com/graphql');

    test('401 is unauthenticated', () {
      final failure = GraphqlFailureMapper.fromHttpStatus(401, message: 'no');
      expect(failure, isA<UnauthenticatedFailure>());
      final typed = failure as UnauthenticatedFailure;
      expect(typed.provider, 'graphql');
      expect(typed.renewalHint, isNotNull);
      expect(typed.message, 'no');
      expect(typed.isRetryable, isFalse);
    });

    test('403 is policy denied', () {
      expect(
        GraphqlFailureMapper.fromHttpStatus(
          403,
          errors: <GraphqlError>[
            const GraphqlError(
              message: 'denied',
              extensions: <String, Object?>{'code': 'FORBIDDEN'},
            ),
          ],
        ),
        isA<PolicyDeniedFailure>(),
      );
      // The status alone decides it: an empty error list must not fall
      // through to the generic 4xx mapping.
      expect(
        GraphqlFailureMapper.fromHttpStatus(403),
        isA<PolicyDeniedFailure>(),
      );
    });

    test('404 is not found', () {
      expect(GraphqlFailureMapper.fromHttpStatus(404), isA<NotFoundFailure>());
    });

    test('408 is a timeout', () {
      expect(GraphqlFailureMapper.fromHttpStatus(408), isA<TimeoutFailure>());
    });

    test('409 is a conflict', () {
      expect(GraphqlFailureMapper.fromHttpStatus(409), isA<ConflictFailure>());
    });

    test('429 is a rate limit carrying Retry-After seconds', () {
      final failure = GraphqlFailureMapper.fromHttpStatus(
        429,
        headers: <String, String>{'retry-after': '7'},
        requestUri: requestUri,
      );
      expect(failure, isA<RateLimitFailure>());
      final typed = failure as RateLimitFailure;
      expect(typed.retryAfter, const Duration(seconds: 7));
      expect(typed.scope, 'api.example.com');
      expect(typed.isRetryable, isTrue);
    });

    test('429 parses an HTTP-date Retry-After', () {
      final at = DateTime.now().toUtc().add(const Duration(seconds: 30));
      final failure = GraphqlFailureMapper.fromHttpStatus(
        429,
        headers: <String, String>{'retry-after': at.toIso8601String()},
      ) as RateLimitFailure;
      expect(failure.retryAfter, isNotNull);
      expect(failure.retryAfter!.inSeconds, greaterThanOrEqualTo(28));
    });

    test('429 parses an IMF-fixdate (RFC 7231) Retry-After', () {
      final at = DateTime.now().toUtc().add(const Duration(seconds: 30));
      final failure = GraphqlFailureMapper.fromHttpStatus(
        429,
        headers: <String, String>{'retry-after': _imfFixdate(at)},
      ) as RateLimitFailure;
      expect(failure.retryAfter, isNotNull);
      expect(failure.retryAfter!.inSeconds, greaterThanOrEqualTo(28));
    });

    test('parses RFC 850 and asctime Retry-After dates', () {
      final at = DateTime.now().toUtc().add(const Duration(seconds: 30));
      expect(
        GraphqlFailureMapper.retryAfter(<String, String>{
          'retry-after': _rfc850(at),
        })!.inSeconds,
        greaterThanOrEqualTo(28),
      );
      expect(
        GraphqlFailureMapper.retryAfter(<String, String>{
          'retry-after': _asctime(at),
        })!.inSeconds,
        greaterThanOrEqualTo(28),
      );
    });

    test('clamps a negative Retry-After to zero', () {
      expect(
        GraphqlFailureMapper.retryAfter(<String, String>{'retry-after': '-5'}),
        Duration.zero,
      );
    });

    test('rejects out-of-range date fields instead of rolling them over', () {
      expect(
        GraphqlFailureMapper.retryAfter(<String, String>{
          'retry-after': 'Sun, 06 Nov 1994 08:49:60 GMT',
        }),
        isNull,
      );
      // 24:00 is out of range even though the minute is valid: the hour is
      // rejected on its own, not only together with a bad minute.
      expect(
        GraphqlFailureMapper.retryAfter(<String, String>{
          'retry-after': 'Sun, 06 Nov 1994 24:00:00 GMT',
        }),
        isNull,
      );
    });

    test('checks the day against the month it names, not its neighbour', () {
      // April has 30 days; the month two back (February) has 29 in 2024.
      // A past date clamps to zero.
      expect(
        GraphqlFailureMapper.retryAfter(<String, String>{
          'retry-after': 'Tue, 30 Apr 2024 00:00:00 GMT',
        }),
        Duration.zero,
      );
    });

    test(
      'an RFC 850 two-digit year more than 50 ahead is the past century',
      () {
        // 96 reads as 2096 - more than 50 years ahead - so it is 1996. The
        // leap day proves the century was subtracted: 1996 is a leap year,
        // 100 AD is not. A past date clamps to zero, a future one would not.
        expect(
          GraphqlFailureMapper.retryAfter(<String, String>{
            'retry-after': 'Tuesday, 29-Feb-96 00:00:00 GMT',
          }),
          Duration.zero,
        );
      },
    );

    test('matches the Retry-After header case-insensitively', () {
      expect(
        GraphqlFailureMapper.retryAfter(<String, String>{'Retry-After': '7'}),
        const Duration(seconds: 7),
      );
      expect(
        GraphqlFailureMapper.retryAfter(<String, String>{
          'RETRY-AFTER': _imfFixdate(
            DateTime.now().toUtc().add(const Duration(seconds: 30)),
          ),
        })!.inSeconds,
        greaterThanOrEqualTo(28),
      );
    });

    test('a Retry-After in the past clamps to zero', () {
      final at = DateTime.now().toUtc().subtract(const Duration(days: 1));
      final failure = GraphqlFailureMapper.fromHttpStatus(
        429,
        headers: <String, String>{'retry-after': at.toIso8601String()},
      ) as RateLimitFailure;
      expect(failure.retryAfter, Duration.zero);
    });

    test('a refined rate limit keeps Retry-After and scope', () {
      final failure = GraphqlFailureMapper.fromHttpStatus(
        400,
        headers: <String, String>{'retry-after': '7'},
        requestUri: requestUri,
        errors: <GraphqlError>[
          const GraphqlError(
            message: 'slow down',
            extensions: <String, Object?>{'code': 'RATE_LIMITED'},
          ),
        ],
      ) as RateLimitFailure;
      expect(failure.retryAfter, const Duration(seconds: 7));
      expect(failure.scope, 'api.example.com');
      expect(failure.code, 'RATE_LIMITED');
    });

    test('an unparseable Retry-After is null', () {
      expect(GraphqlFailureMapper.retryAfter(<String, String>{}), isNull);
      expect(
        GraphqlFailureMapper.retryAfter(<String, String>{
          'retry-after': 'soon',
        }),
        isNull,
      );
    });

    test('5xx is a retryable network failure with the status attached', () {
      final failure = GraphqlFailureMapper.fromHttpStatus(
        503,
        requestUri: requestUri,
        errors: <GraphqlError>[
          const GraphqlError(
            message: 'down',
            extensions: <String, Object?>{'code': 'MAINTENANCE'},
          ),
        ],
      ) as NetworkFailure;
      expect(failure.statusCode, 503);
      expect(failure.requestUri, requestUri);
      expect(failure.reason, NetworkFailureReason.protocol);
      expect(failure.vendorCode, 'MAINTENANCE');
      expect(failure.isRetryable, isTrue);
      expect(failure.message, contains('down'));
    });

    test('a 5xx with no GraphQL error is a retryable network failure', () {
      final failure =
          GraphqlFailureMapper.fromHttpStatus(500) as NetworkFailure;
      expect(failure.statusCode, 500);
      expect(failure.isRetryable, isTrue);
      expect(failure.message, 'GraphQL request failed');
    });

    test('a 400 without a GraphQL error is a non-retryable client failure', () {
      final failure = GraphqlFailureMapper.fromHttpStatus(400);
      expect(failure, isA<UnexpectedFailure>());
      expect(failure.isRetryable, isFalse);
      expect(failure.message, 'GraphQL request failed');
    });

    test('a 422 without a GraphQL error is a non-retryable client failure', () {
      final failure = GraphqlFailureMapper.fromHttpStatus(
        422,
        message: 'bad arguments',
      );
      expect(failure, isA<UnexpectedFailure>());
      expect(failure.isRetryable, isFalse);
      expect(failure.message, 'bad arguments');
    });

    test('a 400 carrying UNAUTHENTICATED refines to unauthenticated', () {
      final failure = GraphqlFailureMapper.fromHttpStatus(
        400,
        errors: <GraphqlError>[
          const GraphqlError(
            message: 'who are you',
            extensions: <String, Object?>{'code': 'UNAUTHENTICATED'},
          ),
        ],
      );
      expect(failure, isA<UnauthenticatedFailure>());
      expect(failure.code, 'UNAUTHENTICATED');
      expect(failure.isRetryable, isFalse);
    });

    test('a 400 carrying FORBIDDEN refines to policy denied', () {
      final failure = GraphqlFailureMapper.fromHttpStatus(
        400,
        errors: <GraphqlError>[
          const GraphqlError(
            message: 'nope',
            extensions: <String, Object?>{'code': 'FORBIDDEN'},
          ),
        ],
      );
      expect(failure, isA<PolicyDeniedFailure>());
      expect(failure.isRetryable, isFalse);
    });

    test('a 500 carrying UNAUTHENTICATED is not retryable', () {
      final failure = GraphqlFailureMapper.fromHttpStatus(
        500,
        errors: <GraphqlError>[
          const GraphqlError(
            message: 'who',
            extensions: <String, Object?>{'code': 'UNAUTHENTICATED'},
          ),
        ],
      );
      expect(failure, isA<UnauthenticatedFailure>());
      expect(failure.isRetryable, isFalse);
    });

    test('a 400 carrying INTERNAL_SERVER_ERROR stays retryable', () {
      final failure = GraphqlFailureMapper.fromHttpStatus(
        400,
        errors: <GraphqlError>[
          const GraphqlError(
            message: 'boom',
            extensions: <String, Object?>{'code': 'INTERNAL_SERVER_ERROR'},
          ),
        ],
      ) as NetworkFailure;
      expect(failure.isRetryable, isTrue);
      expect(failure.statusCode, 400);
    });

    test('client validation codes are not retryable', () {
      for (final code in <String>[
        'GRAPHQL_VALIDATION_FAILED',
        'GRAPHQL_PARSE_FAILED',
        'BAD_USER_INPUT',
      ]) {
        final failure = GraphqlFailureMapper.fromHttpStatus(
          400,
          errors: <GraphqlError>[
            GraphqlError(
              message: 'bad',
              extensions: <String, Object?>{'code': code},
            ),
          ],
        );
        expect(failure.isRetryable, isFalse, reason: code);
        expect(failure.code, code, reason: code);
      }
    });

    test('a 400 with an unknown GraphQL code stays a non-retryable client '
        'failure', () {
      final failure = GraphqlFailureMapper.fromHttpStatus(
        400,
        errors: <GraphqlError>[
          const GraphqlError(
            message: 'weird',
            extensions: <String, Object?>{'code': 'WEIRD'},
          ),
        ],
      );
      expect(failure, isA<UnexpectedFailure>());
      expect(failure.isRetryable, isFalse);
      expect(failure.code, 'WEIRD');
      expect(failure.message, contains('weird'));
    });

    test('a graphql message is folded into the detail', () {
      final failure = GraphqlFailureMapper.fromHttpStatus(
        500,
        message: 'oops',
        errors: <GraphqlError>[const GraphqlError(message: 'inner')],
      ) as NetworkFailure;
      expect(failure.message, 'oops (inner)');
    });
  });

  group('GraphqlFailureMapper.fromGraphqlErrors', () {
    test('maps every recognized code', () {
      final cases = <String, Matcher>{
        'UNAUTHENTICATED': isA<UnauthenticatedFailure>(),
        'FORBIDDEN': isA<PolicyDeniedFailure>(),
        'PERMISSION_DENIED': isA<PolicyDeniedFailure>(),
        'POLICY_DENIED': isA<PolicyDeniedFailure>(),
        'NOT_FOUND': isA<NotFoundFailure>(),
        'CONFLICT': isA<ConflictFailure>(),
        'RATE_LIMITED': isA<RateLimitFailure>(),
        'TOO_MANY_REQUESTS': isA<RateLimitFailure>(),
        'TIMEOUT': isA<TimeoutFailure>(),
        'INTERNAL_SERVER_ERROR': isA<NetworkFailure>(),
        'BAD_GATEWAY': isA<NetworkFailure>(),
        'SERVICE_UNAVAILABLE': isA<NetworkFailure>(),
        'GRAPHQL_VALIDATION_FAILED': isA<UnexpectedFailure>(),
        'GRAPHQL_PARSE_FAILED': isA<UnexpectedFailure>(),
        'BAD_USER_INPUT': isA<UnexpectedFailure>(),
      };
      for (final entry in cases.entries) {
        final failure = GraphqlFailureMapper.fromGraphqlErrors(<GraphqlError>[
          GraphqlError(
            message: 'm',
            extensions: <String, Object?>{'code': entry.key},
          ),
        ]);
        expect(failure, entry.value, reason: entry.key);
        expect(failure.code, entry.key);
      }
    });

    test('an unknown code falls back to a protocol network failure', () {
      final failure = GraphqlFailureMapper.fromGraphqlErrors(<GraphqlError>[
        const GraphqlError(
          message: 'weird',
          extensions: <String, Object?>{'code': 'WEIRD'},
        ),
      ], statusCode: 200) as NetworkFailure;
      expect(failure.reason, NetworkFailureReason.protocol);
      expect(failure.vendorCode, 'WEIRD');
      expect(failure.statusCode, 200);
      expect(failure.message, 'weird');
      // An unrecognized code on a 2xx is a deterministic server answer, the
      // same verdict the identical code gets on a 400: not retryable.
      expect(failure.isRetryable, isFalse);
    });

    test('a code-less error is a non-retryable protocol failure', () {
      final failure = GraphqlFailureMapper.fromGraphqlErrors(
        const <GraphqlError>[GraphqlError(message: 'plain')],
        statusCode: 200,
      ) as NetworkFailure;
      expect(failure.reason, NetworkFailureReason.protocol);
      expect(failure.vendorCode, isNull);
      expect(failure.statusCode, 200);
      expect(failure.isRetryable, isFalse);
    });

    test(
      'an internal server error stays retryable through the code mapping',
      () {
        final failure = GraphqlFailureMapper.fromGraphqlErrors(<GraphqlError>[
          const GraphqlError(
            message: 'boom',
            extensions: <String, Object?>{'code': 'INTERNAL_SERVER_ERROR'},
          ),
        ], statusCode: 200) as NetworkFailure;
        expect(failure.isRetryable, isTrue);
      },
    );

    test('an empty list still names the failure', () {
      final failure = GraphqlFailureMapper.fromGraphqlErrors(
        const <GraphqlError>[],
      ) as NetworkFailure;
      expect(failure.message, 'GraphQL request failed');
      expect(failure.vendorCode, isNull);
    });

    test('joins every error message', () {
      final failure = GraphqlFailureMapper.fromGraphqlErrors(
        const <GraphqlError>[
          GraphqlError(message: 'one'),
          GraphqlError(message: 'two'),
        ],
      );
      expect(failure.message, 'one; two');
    });

    test('the first recognized code wins over earlier unknown ones', () {
      final failure = GraphqlFailureMapper.fromGraphqlErrors(
        const <GraphqlError>[
          GraphqlError(
            message: 'a',
            extensions: <String, Object?>{'code': 'X'},
          ),
          GraphqlError(
            message: 'b',
            extensions: <String, Object?>{'code': 'NOT_FOUND'},
          ),
        ],
      );
      expect(failure, isA<NotFoundFailure>());
    });

    test('SYNC_CURSOR_REJECTED maps to a non-retryable cursor rejection', () {
      final failure = GraphqlFailureMapper.fromGraphqlErrors(<GraphqlError>[
        const GraphqlError(
          message: 'stale cursor',
          extensions: <String, Object?>{'code': 'SYNC_CURSOR_REJECTED'},
        ),
      ]);
      expect(failure, isA<SyncCursorRejectedFailure>());
      expect(failure.isRetryable, isFalse);
      expect(failure.code, 'SYNC_CURSOR_REJECTED');
      expect(failure.message, contains('stale cursor'));
    });

    test('a rate-limited error preserves Retry-After and scope', () {
      final failure = GraphqlFailureMapper.fromGraphqlErrors(
        <GraphqlError>[
          const GraphqlError(
            message: 'slow down',
            extensions: <String, Object?>{'code': 'RATE_LIMITED'},
          ),
        ],
        headers: <String, String>{'Retry-After': '30'},
        requestUri: Uri.parse('https://api.example.com/graphql'),
      );
      expect(failure, isA<RateLimitFailure>());
      expect(
        (failure as RateLimitFailure).retryAfter,
        const Duration(seconds: 30),
      );
      expect(failure.scope, 'api.example.com');
    });
  });

  group('GraphqlFailureMapper.fromException', () {
    test('normalizes a timeout', () {
      expect(
        GraphqlFailureMapper.fromException(TimeoutException('slow')),
        isA<TimeoutFailure>(),
      );
    });

    test(
      'normalizes a WebSocketChannelException to a retryable network failure',
      () {
        final failure = GraphqlFailureMapper.fromException(
          WebSocketChannelException('handshake failed'),
        );
        expect(failure, isA<NetworkFailure>());
        expect(failure.isRetryable, isTrue);
        expect((failure as NetworkFailure).reason, NetworkFailureReason.reset);
      },
    );

    test('normalizes a WebSocketChannelException wrapping a TimeoutException '
        'to a timeout', () {
      final failure = GraphqlFailureMapper.fromException(
        WebSocketChannelException.from(TimeoutException('slow')),
      );
      expect(failure, isA<TimeoutFailure>());
    });

    test('normalizes an unknown error', () {
      final failure = GraphqlFailureMapper.fromException(StateError('bad'));
      expect(failure, isA<UnexpectedFailure>());
      expect(failure.message, contains('bad'));
    });

    test('passes an AppFailure through unchanged', () {
      const original = CancelledFailure(message: 'stop');
      expect(GraphqlFailureMapper.fromException(original), same(original));
    });
  });
}
