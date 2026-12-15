import 'graphql_error.dart';

/// A GraphQL response as it arrived from a transport, with the data payload
/// still untyped.
///
/// The response envelope keeps what the server said *around* the data as well:
/// response headers (a rotating `vendure-auth-token` or `set-cookie` is
/// how a session survives) and the protocol extensions.
final class GraphqlWireResponse {
  const GraphqlWireResponse({
    this.data,
    this.errors = const <GraphqlError>[],
    this.extensions = const <String, Object?>{},
    this.headers = const <String, String>{},
    this.statusCode,
  });

  /// The untyped `data` payload; `null` on a pure error response.
  final Map<String, Object?>? data;

  /// The errors the server returned beside (or instead of) the data.
  final List<GraphqlError> errors;

  /// The response-level `extensions` map.
  final Map<String, Object?> extensions;

  /// The HTTP response headers, when the transport has them.
  final Map<String, String> headers;

  /// The HTTP status code, when the transport has one.
  final int? statusCode;

  /// Whether the response carries at least one error.
  bool get hasErrors => errors.isNotEmpty;

  /// Parses a GraphQL response body.
  ///
  /// Throws a [FormatException] when [json] is not a map: a non-conforming
  /// body is a protocol failure the caller maps, not a value to guess at.
  /// Every other field is decoded defensively.
  factory GraphqlWireResponse.fromJson(
    Object? json, {
    Map<String, String> headers = const <String, String>{},
    int? statusCode,
  }) {
    if (json is! Map) {
      throw FormatException(
        'A GraphQL response must be a JSON object, got ${json.runtimeType}',
      );
    }
    final rawData = json['data'];
    final rawErrors = json['errors'];
    final rawExtensions = json['extensions'];
    return GraphqlWireResponse(
      data: rawData is Map
          ? Map<String, Object?>.unmodifiable(
              rawData.map((key, value) => MapEntry(key.toString(), value)),
            )
          : null,
      errors: rawErrors is List
          ? List<GraphqlError>.unmodifiable(
              rawErrors.map(GraphqlError.fromJson),
            )
          : const <GraphqlError>[],
      extensions: rawExtensions is Map
          ? Map<String, Object?>.unmodifiable(
              rawExtensions.map(
                (key, value) => MapEntry(key.toString(), value),
              ),
            )
          : const <String, Object?>{},
      headers: Map<String, String>.unmodifiable(headers),
      statusCode: statusCode,
    );
  }
}

/// A GraphQL response whose `data` payload has been decoded into `T`.
///
/// [data] is `null` only when the server sent none; [errors] is preserved even
/// beside successfully decoded data, because GraphQL allows a partial answer.
final class GraphqlResponseEnvelope<T> {
  const GraphqlResponseEnvelope({
    this.data,
    this.errors = const <GraphqlError>[],
    this.extensions = const <String, Object?>{},
    this.headers = const <String, String>{},
    this.statusCode,
  });

  /// The decoded data payload.
  final T? data;

  /// The errors the server returned beside (or instead of) the data.
  final List<GraphqlError> errors;

  /// The response-level `extensions` map.
  final Map<String, Object?> extensions;

  /// The HTTP response headers, when the transport has them.
  final Map<String, String> headers;

  /// The HTTP status code, when the transport has one.
  final int? statusCode;

  /// Whether the response carries at least one error.
  bool get hasErrors => errors.isNotEmpty;

  /// Re-types this envelope as `R`.
  ///
  /// The data is narrowed with a checked cast, so a wrong `R` throws instead
  /// of smuggling a value through the erased type - the behavior a test fake
  /// relies on when it scripts a typed response.
  GraphqlResponseEnvelope<R> cast<R>() {
    final value = data;
    return GraphqlResponseEnvelope<R>(
      data: value is R ? value : (value == null ? null : value as R),
      errors: errors,
      extensions: extensions,
      headers: headers,
      statusCode: statusCode,
    );
  }
}
