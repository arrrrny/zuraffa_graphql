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
        if (refined != null) return refined;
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
  static AppFailure fromGraphqlErrors(
    List<GraphqlError> errors, {
    int? statusCode,
  }) {
    final message = errors.isEmpty
        ? 'GraphQL request failed'
        : errors.map((error) => error.message).join('; ');
    final mapped = _firstMappedError(
      errors,
      message: message,
      statusCode: statusCode,
    );
    if (mapped != null) return mapped;
    return AppFailure.network(
      message: message,
      statusCode: statusCode,
      reason: NetworkFailureReason.protocol,
      vendorCode: _firstCode(errors),
    );
  }

  /// Normalizes a raw exception thrown by a transport or client.
  ///
  /// Delegates to the kernel's total [AppFailure.from], which already knows
  /// `TimeoutException`, `SocketException` and `http.ClientException` by
  /// runtime type.
  static AppFailure fromException(Object error, [StackTrace? stackTrace]) =>
      AppFailure.from(error, stackTrace);

  /// The `Retry-After` wait, in seconds or as an HTTP date, when the server
  /// sent one.
  static Duration? retryAfter(Map<String, String> headers) {
    final raw = headers['retry-after'];
    if (raw == null) return null;
    final seconds = int.tryParse(raw.trim());
    if (seconds != null) return Duration(seconds: seconds);
    final date = DateTime.tryParse(raw);
    if (date == null) return null;
    final wait = date.difference(DateTime.now().toUtc());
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
