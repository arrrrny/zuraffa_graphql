import 'dart:async';

import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:zuraffa_core/zuraffa_core.dart';

import '../wire/graphql_error.dart';

/// Maps HTTP and GraphQL error surfaces onto the typed [AppFailure]
/// vocabulary.
///
/// The mapping is intentionally one-way and total: any input - a status code,
/// a header map, a raw exception, a list of GraphQL errors - produces an
/// [AppFailure], never a raw exception. The variants are the kernel's, so a
/// caller can `switch` exhaustively without knowing this package exists.
abstract final class GraphqlFailureMapper {
  /// The failure for a non-2xx HTTP response.
  ///
  /// * `401` - [UnauthenticatedFailure] (renew the session).
  /// * `403` - [PolicyDeniedFailure].
  /// * `404` - [NotFoundFailure].
  /// * `408` - [TimeoutFailure].
  /// * `409` - [ConflictFailure].
  /// * `429` - [RateLimitFailure], carrying `Retry-After` when present.
  /// * `5xx` - retryable [NetworkFailure] with the status attached.
  /// * any other `4xx` - non-retryable [UnexpectedFailure]: a client error
  ///   (malformed query, bad arguments) cannot succeed on retry.
  /// * anything else - [NetworkFailure] with the status attached.
  ///
  /// A GraphQL error code in [errors] refines the status when it names a more
  /// specific cause (e.g. `UNAUTHENTICATED` on a `400`).
  static AppFailure fromHttpStatus(
    int statusCode, {
    Map<String, String> headers = const <String, String>{},
    String? message,
    Uri? requestUri,
    List<GraphqlError> errors = const <GraphqlError>[],
  }) {
    final detail = _detail(message, errors);
    switch (statusCode) {
      case 401:
        return AppFailure.unauthenticated(
          message: detail,
          provider: 'graphql',
          renewalHint: 'Refresh the access token and retry',
          code: _firstCode(errors),
        );
      case 403:
        return AppFailure.policyDenied(
          message: detail,
          code: _firstCode(errors),
        );
      case 404:
        return AppFailure.notFound(message: detail, code: _firstCode(errors));
      case 408:
        return AppFailure.timeout(message: detail, code: _firstCode(errors));
      case 409:
        return AppFailure.conflict(message: detail, code: _firstCode(errors));
      case 429:
        return AppFailure.rateLimit(
          message: detail,
          retryAfter: retryAfter(headers),
          scope: requestUri?.host,
          code: _firstCode(errors),
        );
      default:
        final refined = _firstMappedError(
          errors,
          message: detail,
          statusCode: statusCode,
        );
        if (refined != null) {
          if (refined is RateLimitFailure) {
            return refined.copyWith(
              retryAfter: retryAfter(headers),
              scope: requestUri?.host,
            );
          }
          return refined;
        }
        if (statusCode >= 400 && statusCode < 500) {
          return AppFailure.unexpected(
            message: detail,
            code: _firstCode(errors),
          );
        }
        return AppFailure.network(
          message: detail,
          statusCode: statusCode,
          requestUri: requestUri,
          reason: NetworkFailureReason.protocol,
          vendorCode: _firstCode(errors),
        );
    }
  }

  /// The failure for a GraphQL `errors` list.
  ///
  /// The first error carrying a recognized `extensions.code` decides the
  /// variant; an unrecognized or absent code is a protocol-level
  /// [NetworkFailure] carrying the code as the vendor code. The message joins
  /// every error so no server message is lost.
  ///
  /// An unrecognized or absent code is a deterministic server answer: it is
  /// reported as a protocol [NetworkFailure] that is **not** retryable, the
  /// same verdict [fromHttpStatus] gives the same code on a 4xx.
  static AppFailure fromGraphqlErrors(
    List<GraphqlError> errors, {
    int? statusCode,
    Map<String, String> headers = const <String, String>{},
    Uri? requestUri,
  }) {
    final message = errors.isEmpty
        ? 'GraphQL request failed'
        : errors.map((error) => error.message).join('; ');
    final mapped = _firstMappedError(
      errors,
      message: message,
      statusCode: statusCode,
    );
    if (mapped != null) {
      if (mapped is RateLimitFailure) {
        return mapped.copyWith(
          retryAfter: retryAfter(headers),
          scope: requestUri?.host,
        );
      }
      return mapped;
    }
    return (AppFailure.network(
      message: message,
      statusCode: statusCode,
      reason: NetworkFailureReason.protocol,
      vendorCode: _firstCode(errors),
    ) as NetworkFailure).copyWith(isRetryable: false);
  }

  /// Normalizes a raw exception thrown by a transport or client.
  ///
  /// A [WebSocketChannelException] maps onto a retryable [NetworkFailure] with
  /// reason [NetworkFailureReason.reset] — or a [TimeoutFailure] when it wraps
  /// a `TimeoutException` — because the kernel's [AppFailure.from] only
  /// recognizes `TimeoutException`, `SocketException` and `http.ClientException`
  /// by runtime type and would otherwise report a socket failure as
  /// non-retryable [UnexpectedFailure].
  ///
  /// Every other error delegates to the kernel's total [AppFailure.from],
  /// which already knows `TimeoutException`, `SocketException` and
  /// `http.ClientException` by runtime type.
  static AppFailure fromException(Object error, [StackTrace? stackTrace]) {
    if (error is WebSocketChannelException) {
      final inner = error.inner;
      if (inner is TimeoutException) {
        return AppFailure.timeout(message: error.toString());
      }
      return AppFailure.network(
        message: error.toString(),
        reason: NetworkFailureReason.reset,
      );
    }
    return AppFailure.from(error, stackTrace);
  }

  /// The `Retry-After` wait, in seconds or as an HTTP date, when the server
  /// sent one.
  ///
  /// The header name matches case-insensitively, and the date accepts the
  /// RFC 7231 HTTP-date forms (`IMF-fixdate`, RFC 850, asctime) as well as
  /// ISO-8601. Parsing stays pure Dart so web targets remain supported.
  static Duration? retryAfter(Map<String, String> headers) {
    final raw = _header(headers, 'retry-after');
    if (raw == null) return null;
    final value = raw.trim();
    final seconds = int.tryParse(value);
    if (seconds != null) {
      return seconds.isNegative ? Duration.zero : Duration(seconds: seconds);
    }
    final date = _parseHttpDate(value) ?? DateTime.tryParse(value);
    if (date == null) return null;
    final wait = date.toUtc().difference(DateTime.now().toUtc());
    return wait.isNegative ? Duration.zero : wait;
  }

  static AppFailure? _firstMappedError(
    List<GraphqlError> errors, {
    required String message,
    int? statusCode,
  }) {
    for (final error in errors) {
      final mapped = _fromGraphqlCode(
        error.code,
        message: message,
        statusCode: statusCode,
      );
      if (mapped != null) return mapped;
    }
    return null;
  }

  static String? _header(Map<String, String> headers, String name) {
    final direct = headers[name];
    if (direct != null) return direct;
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == name) return entry.value;
    }
    return null;
  }

  static const _months = <String>[
    'jan', 'feb', 'mar', 'apr', 'may', 'jun', //
    'jul', 'aug', 'sep', 'oct', 'nov', 'dec',
  ];

  // `Sun, 06 Nov 1994 08:49:37 GMT` - IMF-fixdate / RFC 1123.
  static final _imfFixdate = RegExp(
    r'^[A-Za-z]{3},\s*(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+'
    r'(\d{1,2}):(\d{2}):(\d{2})\s+GMT$',
  );

  // `Sunday, 06-Nov-94 08:49:37 GMT` - RFC 850.
  static final _rfc850 = RegExp(
    r'^[A-Za-z]+,\s*(\d{1,2})-([A-Za-z]{3})-(\d{2})\s+'
    r'(\d{1,2}):(\d{2}):(\d{2})\s+GMT$',
  );

  // `Sun Nov  6 08:49:37 1994` - asctime.
  static final _asctime = RegExp(
    r'^[A-Za-z]{3}\s+([A-Za-z]{3})\s+(\d{1,2})\s+'
    r'(\d{1,2}):(\d{2}):(\d{2})\s+(\d{4})$',
  );

  /// Parses an RFC 7231 HTTP-date, or returns null when [raw] is not one.
  static DateTime? _parseHttpDate(String raw) {
    final imf = _imfFixdate.firstMatch(raw);
    if (imf != null) {
      return _utcDate(
        int.parse(imf[3]!),
        _month(imf[2]!),
        int.parse(imf[1]!),
        int.parse(imf[4]!),
        int.parse(imf[5]!),
        int.parse(imf[6]!),
      );
    }
    final rfc850 = _rfc850.firstMatch(raw);
    if (rfc850 != null) {
      // A two-digit year more than 50 years ahead means the past century.
      var year = 2000 + int.parse(rfc850[3]!);
      if (year > DateTime.now().year + 50) year -= 100;
      return _utcDate(
        year,
        _month(rfc850[2]!),
        int.parse(rfc850[1]!),
        int.parse(rfc850[4]!),
        int.parse(rfc850[5]!),
        int.parse(rfc850[6]!),
      );
    }
    final asctime = _asctime.firstMatch(raw);
    if (asctime != null) {
      return _utcDate(
        int.parse(asctime[6]!),
        _month(asctime[1]!),
        int.parse(asctime[2]!),
        int.parse(asctime[3]!),
        int.parse(asctime[4]!),
        int.parse(asctime[5]!),
      );
    }
    return null;
  }

  static int? _month(String name) {
    final index = _months.indexOf(name.toLowerCase());
    return index < 0 ? null : index + 1;
  }

  static DateTime? _utcDate(
    int year,
    int? month,
    int day,
    int hour,
    int minute,
    int second,
  ) {
    if (month == null || day < 1 || hour > 23 || minute > 59 || second > 59) {
      return null;
    }
    if (day > DateTime.utc(year, month + 1, 0).day) return null;
    return DateTime.utc(year, month, day, hour, minute, second);
  }

  static AppFailure? _fromGraphqlCode(
    String? code, {
    required String message,
    int? statusCode,
  }) {
    switch (code) {
      case 'UNAUTHENTICATED':
        return AppFailure.unauthenticated(
          message: message,
          provider: 'graphql',
          renewalHint: 'Refresh the access token and retry',
          code: code,
        );
      case 'FORBIDDEN':
      case 'PERMISSION_DENIED':
      case 'POLICY_DENIED':
        return AppFailure.policyDenied(message: message, code: code);
      case 'NOT_FOUND':
        return AppFailure.notFound(message: message, code: code);
      case 'CONFLICT':
        return AppFailure.conflict(message: message, code: code);
      case 'SYNC_CURSOR_REJECTED':
        return AppFailure.syncCursorRejected(message: message, code: code);
      case 'RATE_LIMITED':
      case 'TOO_MANY_REQUESTS':
        return AppFailure.rateLimit(message: message, code: code);
      case 'TIMEOUT':
        return AppFailure.timeout(message: message, code: code);
      case 'GRAPHQL_VALIDATION_FAILED':
      case 'GRAPHQL_PARSE_FAILED':
      case 'BAD_USER_INPUT':
        return AppFailure.unexpected(message: message, code: code);
      case 'INTERNAL_SERVER_ERROR':
      case 'BAD_GATEWAY':
      case 'SERVICE_UNAVAILABLE':
        return AppFailure.network(
          message: message,
          statusCode: statusCode,
          reason: NetworkFailureReason.protocol,
          code: code,
          vendorCode: code,
        );
      default:
        return null;
    }
  }

  static String _detail(String? message, List<GraphqlError> errors) {
    final graphql = errors.map((error) => error.message).join('; ');
    if (message == null || message.isEmpty) {
      return graphql.isEmpty ? 'GraphQL request failed' : graphql;
    }
    return graphql.isEmpty ? message : '$message ($graphql)';
  }

  static String? _firstCode(List<GraphqlError> errors) {
    for (final error in errors) {
      final code = error.code;
      if (code != null) return code;
    }
    return null;
  }
}
