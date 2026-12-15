/// One error entry of a GraphQL response.
///
/// The GraphQL spec allows a server to answer `data` and `errors` together
/// (partial results), so an error is a value carried beside the data - never a
/// thrown exception. Every field is decoded defensively: the payload arrives
/// from the network and a malformed entry must not crash the driver.
final class GraphqlError {
  const GraphqlError({
    required this.message,
    this.path = const <Object?>[],
    this.locations = const <GraphqlSourceLocation>[],
    this.extensions = const <String, Object?>{},
  });

  /// The human-readable error message.
  final String message;

  /// The response path the error belongs to, e.g. `['product', 'name']`.
  final List<Object?> path;

  /// The document locations the error points at.
  final List<GraphqlSourceLocation> locations;

  /// The server-defined extension map, carrying the machine-readable `code`.
  final Map<String, Object?> extensions;

  /// The machine-readable error code (`extensions.code`), when the server
  /// sent one - `UNAUTHENTICATED`, `FORBIDDEN`, `BAD_USER_INPUT`, ...
  String? get code {
    final value = extensions['code'];
    return value is String ? value : null;
  }

  /// Decodes [json], tolerating every malformed shape.
  ///
  /// A non-map entry decodes to a placeholder error naming the bad value
  /// instead of being dropped: an error the server sent must never vanish
  /// silently, and a count mismatch would hide one.
  factory GraphqlError.fromJson(Object? json) {
    if (json is! Map) {
      return GraphqlError(message: 'Malformed GraphQL error: $json');
    }
    final rawMessage = json['message'];
    final rawPath = json['path'];
    final rawLocations = json['locations'];
    final rawExtensions = json['extensions'];
    return GraphqlError(
      message: rawMessage is String ? rawMessage : 'Unknown GraphQL error',
      path: rawPath is List ? List<Object?>.unmodifiable(rawPath) : const [],
      locations: rawLocations is List
          ? List<GraphqlSourceLocation>.unmodifiable(
              rawLocations.map(GraphqlSourceLocation.fromJson),
            )
          : const [],
      extensions: rawExtensions is Map
          ? Map<String, Object?>.unmodifiable(
              rawExtensions.map(
                (key, value) => MapEntry(key.toString(), value),
              ),
            )
          : const {},
    );
  }

  /// The wire form of this error.
  Map<String, Object?> toJson() => <String, Object?>{
    'message': message,
    if (path.isNotEmpty) 'path': path,
    if (locations.isNotEmpty)
      'locations': locations.map((location) => location.toJson()).toList(),
    if (extensions.isNotEmpty) 'extensions': extensions,
  };

  @override
  String toString() => code == null ? message : '[$code] $message';
}

/// A line/column location inside a GraphQL document.
final class GraphqlSourceLocation {
  const GraphqlSourceLocation({required this.line, required this.column});

  /// Decodes [json] into a location; missing or non-integer coordinates are
  /// read as `0` so a malformed entry never throws.
  factory GraphqlSourceLocation.fromJson(Object? json) {
    if (json is! Map) return const GraphqlSourceLocation(line: 0, column: 0);
    final line = json['line'];
    final column = json['column'];
    return GraphqlSourceLocation(
      line: line is int ? line : 0,
      column: column is int ? column : 0,
    );
  }

  /// One-based line number.
  final int line;

  /// One-based column number.
  final int column;

  /// The wire form of this location.
  Map<String, Object?> toJson() => <String, Object?>{
    'line': line,
    'column': column,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GraphqlSourceLocation &&
          other.line == line &&
          other.column == column;

  @override
  int get hashCode => Object.hash(line, column);
}
