import 'package:zorphy_annotation/zorphy_annotation.dart';

import 'graphql_source_location.dart';

export 'graphql_source_location.dart';

part 'graphql_error.zorphy.dart';

/// One error entry of a GraphQL response.
///
/// The GraphQL spec allows a server to answer `data` and `errors` together
/// (partial results), so an error is a value carried beside the data - never a
/// thrown exception.
///
/// It is a Zorphy value archetype (AGENTS.md rules 7 and 10): equality,
/// `copyWith` and the wire codec are generated from the fields below, never
/// hand-written.
@ZorphyValue()
abstract class $GraphqlError {
  /// The human-readable error message.
  final String message;

  /// The response path the error belongs to, e.g. `['product', 'name']`.
  final List<Object?> path;

  /// The document locations the error points at.
  final List<$GraphqlSourceLocation> locations;

  /// The server-defined extension map, carrying the machine-readable `code`.
  final Map<String, Object?> extensions;

  // coverage:ignore-start an abstract spec is never instantiated
  const $GraphqlError({
    required this.message,
    this.path = const <Object?>[],
    this.locations = const <$GraphqlSourceLocation>[],
    this.extensions = const <String, Object?>{},
  });
  // coverage:ignore-end
}

/// Derived members of the generated [GraphqlError] value.
extension GraphqlErrorX on GraphqlError {
  /// The machine-readable error code (`extensions.code`), when the server
  /// sent one - `UNAUTHENTICATED`, `FORBIDDEN`, `BAD_USER_INPUT`, ...
  String? get code {
    final value = extensions['code'];
    return value is String ? value : null;
  }
}
