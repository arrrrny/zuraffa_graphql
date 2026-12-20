import 'package:zorphy_annotation/zorphy_annotation.dart';

import 'graphql_error.dart';

part 'graphql_response.zorphy.dart';

/// A GraphQL response as it arrived from a transport, with the data payload
/// still untyped.
///
/// The response envelope keeps what the server said *around* the data as well:
/// response headers (a rotating `vendure-auth-token` or `set-cookie` is
/// how a session survives) and the protocol extensions.
///
/// It is a Zorphy value archetype (AGENTS.md rules 7 and 10): equality,
/// `copyWith` and the wire codec are generated from the fields below, never
/// hand-written. [headers] and [statusCode] are transport metadata, so the
/// generated codec ignores them.
@ZorphyValue()
abstract class $GraphqlWireResponse {
  /// The untyped `data` payload; `null` on a pure error response.
  final Map<String, Object?>? data;

  /// The errors the server returned beside (or instead of) the data.
  final List<$GraphqlError> errors;

  /// The response-level `extensions` map.
  final Map<String, Object?> extensions;

  /// The HTTP response headers, when the transport has them.
  @ZorphyField<GraphqlWireResponse, Map<String, String>>(ignore: true)
  final Map<String, String> headers;

  /// The HTTP status code, when the transport has one.
  @ZorphyField<GraphqlWireResponse, int?>(ignore: true)
  final int? statusCode;

  // coverage:ignore-start an abstract spec is never instantiated
  const $GraphqlWireResponse({
    this.data,
    this.errors = const <$GraphqlError>[],
    this.extensions = const <String, Object?>{},
    this.headers = const <String, String>{},
    this.statusCode,
  });
  // coverage:ignore-end
}

/// Derived members of the generated [GraphqlWireResponse] value.
extension GraphqlWireResponseX on GraphqlWireResponse {
  /// Whether the response carries at least one error.
  bool get hasErrors => errors.isNotEmpty;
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
