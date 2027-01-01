// dart format width=80
part of 'graphql_source_location.dart';

// ignore_for_file: type=lint
final class GraphqlSourceLocation
    implements ZorphyValueBase, ZorphyBoundedWireEncodable {
  /// Mirrors the spec constructor, so a caller can build this value
  /// where a constant is required — an annotation, a `const` default.
  ///
  /// The parameters are FIELD FORMALS: no collection field is copied, so
  /// a mutable collection handed here becomes this value's contents.
  /// Pass an immutable collection, or use [fromTrusted], which snapshots
  /// every collection it is handed.
  const GraphqlSourceLocation({required this.line, required this.column});

  const GraphqlSourceLocation.fromTrusted({
    required this.line,
    required this.column,
  });

  final int line;

  final int column;

  static const GraphqlSourceLocationLenses lenses =
      GraphqlSourceLocationLenses();

  static const ZorphyValueDescriptor<GraphqlSourceLocation> descriptor =
      _GraphqlSourceLocationDescriptor._();

  static const String linePointer = '/line';

  static const String columnPointer = '/column';

  GraphqlSourceLocationCopyWith get copyWith =>
      _GraphqlSourceLocationCopyWith(this);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GraphqlSourceLocation &&
        this.line == other.line &&
        this.column == other.column;
  }

  @override
  int get hashCode => Object.hashAll([line, column]);

  @override
  String toString() =>
      'GraphqlSourceLocation(line: ${line}, column: ${column})';

  static ZorphyBoundaryResult<GraphqlSourceLocation> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) {
    final violations = <FieldViolation>[];
    var rawMap = raw;
    final persistedVersion = rawMap['schemaVersion'] ?? 1;
    if (persistedVersion is! int) {
      violations.add(
        FieldViolation(
          path: '/schemaVersion',
          expected: 'int',
          actual: _boundaryDescribe(persistedVersion),
        ),
      );
    } else if (persistedVersion > 1) {
      violations.add(
        FieldViolation(
          path: '/schemaVersion',
          expected: 'int <= 1',
          actual: _boundaryDescribe(persistedVersion),
        ),
      );
    } else if (persistedVersion < 1) {
      rawMap = rawMap;
    }
    if (rawMap.containsKey('schemaVersion')) {
      rawMap = Map<String, Object?>.of(rawMap)..remove('schemaVersion');
    }
    if (depth > maxDepth) {
      return BoundaryErr<GraphqlSourceLocation>(
        targetType: 'GraphqlSourceLocation',
        violations: <FieldViolation>[
          FieldViolation(
            path: '',
            expected: 'depth <= $maxDepth',
            actual: 'depth $depth',
            code: 'max_depth_exceeded',
          ),
        ],
      );
    }
    if (mode == ZorphyWireMode.strict) {
      for (final key in rawMap.keys) {
        if (!<String>{'line', 'column'}.contains(key)) {
          violations.add(
            FieldViolation(
              path: '/${ZorphyPatchWire.pointerToken(key)}',
              expected: 'a declared field',
              actual: 'unknown key',
              code: 'unknown_field',
            ),
          );
        }
      }
    }
    final Object? raw_line = rawMap['line'];
    final int? _line = _boundaryAs<int>(raw_line, linePointer, violations);
    final Object? raw_column = rawMap['column'];
    final int? _column = _boundaryAs<int>(
      raw_column,
      columnPointer,
      violations,
    );
    if (violations.isNotEmpty) {
      return BoundaryErr<GraphqlSourceLocation>(
        targetType: 'GraphqlSourceLocation',
        violations: violations,
      );
    }
    return BoundaryOk<GraphqlSourceLocation>(
      GraphqlSourceLocation.fromTrusted(line: _line!, column: _column!),
    );
  }

  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) {
    if (depth > maxDepth) {
      throw StateError(
        'max_depth_exceeded: depth $depth > maxDepth $maxDepth while encoding GraphqlSourceLocation',
      );
    }
    final map = <String, Object?>{};
    map['line'] = this.line;
    map['column'] = this.column;
    return map;
  }

  static ZorphyBoundaryResult<GraphqlSourceLocation> fromJson(
    Map<String, dynamic> json,
  ) {
    return GraphqlSourceLocation.fromWire(json);
  }

  Map<String, dynamic> toJson() {
    return toWire();
  }

  /// Resolves a JSON Pointer into a [ZorphyLens] over [GraphqlSourceLocation].
  ///
  /// One switch step per segment, so a pointer costs O(depth)
  /// — no regex, no mirrors, no reflective lookup.
  ///
  /// A pointer this node does not carry answers `null`.
  static ZorphyLens<GraphqlSourceLocation, Object?>? resolvePath(
    String pointer,
  ) {
    return switch (pointer) {
      linePointer => ZorphyLens<GraphqlSourceLocation, Object?>(
        path: linePointer,
        get: (root) => root.line,
        set: (root, value) => root.copyWith(line: value as int),
      ),
      columnPointer => ZorphyLens<GraphqlSourceLocation, Object?>(
        path: columnPointer,
        get: (root) => root.column,
        set: (root, value) => root.copyWith(column: value as int),
      ),
      _ => null,
    };
  }
}

abstract interface class GraphqlSourceLocationCopyWith {
  GraphqlSourceLocation call({int? line, int? column});
}

final class _GraphqlSourceLocationCopyWith
    implements GraphqlSourceLocationCopyWith {
  const _GraphqlSourceLocationCopyWith(this._value);

  final GraphqlSourceLocation _value;

  @override
  GraphqlSourceLocation call({Object? line, Object? column}) {
    _value;
    return GraphqlSourceLocation.fromTrusted(
      line: line == null ? _value.line : line as int,
      column: column == null ? _value.column : column as int,
    );
  }
}

class GraphqlSourceLocationMockData {
  GraphqlSourceLocationMockData._();

  static GraphqlSourceLocation single({int seed = 0, int depth = 0}) {
    return GraphqlSourceLocation.fromTrusted(
      line: seed % 97 + 844,
      column: seed % 97 + 134,
    );
  }

  static GraphqlSourceLocation? maybeSingle({int seed = 0, int depth = 0}) {
    try {
      return single(seed: seed, depth: depth);
    } on UnsupportedError {
      return null;
    }
  }

  static List<GraphqlSourceLocation> list({int count = 10}) {
    return List<GraphqlSourceLocation>.generate(
      count,
      (index) => single(seed: index),
    );
  }
}

class GraphqlSourceLocationWireFixtures {
  GraphqlSourceLocationWireFixtures._();

  static Map<String, Object?> validMap({int seed = 0}) {
    return GraphqlSourceLocationMockData.single(seed: seed).toWire();
  }

  static List<Map<String, Object?>> corruptMaps() {
    final base = validMap();
    final maps = <Map<String, Object?>>[];
    maps.add(Map<String, Object?>.of(base)..remove('line'));
    maps.add(Map<String, Object?>.of(base)..['line'] = 'not-an-int');
    maps.add(Map<String, Object?>.of(base)..remove('column'));
    maps.add(Map<String, Object?>.of(base)..['column'] = 'not-an-int');
    return maps;
  }
}

String _boundaryDescribe(Object? value) {
  if (value == null) {
    return 'null';
  }
  final text = value.toString();
  final clipped = text.length > 60 ? '${text.substring(0, 60)}…' : text;
  return '${value.runtimeType} ("$clipped")';
}

T? _boundaryAs<T>(Object? value, String path, List<FieldViolation> violations) {
  if (value is T) {
    return value;
  }
  violations.add(
    FieldViolation(
      path: path,
      expected: '$T',
      actual: _boundaryDescribe(value),
    ),
  );
  return null;
}

/// Typed lenses over [GraphqlSourceLocation] — one per writable field.
///
/// Compose with `then` to reach a nested value:
/// `GraphqlSourceLocation.lenses.<field>.then(<Nested>.lenses.<leaf>)`.
final class GraphqlSourceLocationLenses {
  const GraphqlSourceLocationLenses();

  ZorphyLens<GraphqlSourceLocation, int> get line =>
      const ZorphyLens<GraphqlSourceLocation, int>(
        path: GraphqlSourceLocation.linePointer,
        get: _getLine,
        set: _setLine,
      );

  static int _getLine(GraphqlSourceLocation root) => root.line;

  static GraphqlSourceLocation _setLine(
    GraphqlSourceLocation root,
    int value,
  ) => root.copyWith(line: value);

  ZorphyLens<GraphqlSourceLocation, int> get column =>
      const ZorphyLens<GraphqlSourceLocation, int>(
        path: GraphqlSourceLocation.columnPointer,
        get: _getColumn,
        set: _setColumn,
      );

  static int _getColumn(GraphqlSourceLocation root) => root.column;

  static GraphqlSourceLocation _setColumn(
    GraphqlSourceLocation root,
    int value,
  ) => root.copyWith(column: value);
}

/// Typed field descriptors over [GraphqlSourceLocation] — one
/// `ZorphyField` per payload field, inherited fields
/// included (issue #247).
///
/// Query with the predicate methods, sort with `asc` /
/// `desc`, resolve wire pointers through
/// `GraphqlSourceLocationFields.all`.
abstract final class GraphqlSourceLocationFields {
  static const ZorphyField<GraphqlSourceLocation, int> line =
      ZorphyField<GraphqlSourceLocation, int>(
        name: 'line',
        jsonKey: 'line',
        pointer: GraphqlSourceLocation.linePointer,
        get: _getLine,
        set: _setLine,
      );

  static const ZorphyField<GraphqlSourceLocation, int> column =
      ZorphyField<GraphqlSourceLocation, int>(
        name: 'column',
        jsonKey: 'column',
        pointer: GraphqlSourceLocation.columnPointer,
        get: _getColumn,
        set: _setColumn,
      );

  static final List<ZorphyField<GraphqlSourceLocation, Object?>> all =
      List.unmodifiable([line.asObject, column.asObject]);

  static int _getLine(GraphqlSourceLocation root) => root.line;

  static GraphqlSourceLocation _setLine(
    GraphqlSourceLocation root,
    int value,
  ) => root.copyWith(line: value);

  static int _getColumn(GraphqlSourceLocation root) => root.column;

  static GraphqlSourceLocation _setColumn(
    GraphqlSourceLocation root,
    int value,
  ) => root.copyWith(column: value);
}

/// The reflection-free value descriptor for [GraphqlSourceLocation] (arrrrny/zorphy#1167).
final class _GraphqlSourceLocationDescriptor
    implements ZorphyValueDescriptor<GraphqlSourceLocation> {
  const _GraphqlSourceLocationDescriptor._();

  static final List<ZorphyDescriptorField<GraphqlSourceLocation, Object?>>
  _descriptorAllFields = [
    (ZorphyDescriptorField<GraphqlSourceLocation, Object?>(
      'line',
      (entity) => entity.line,
      (entity, value) => entity.copyWith(line: value as int),
    )),
    (ZorphyDescriptorField<GraphqlSourceLocation, Object?>(
      'column',
      (entity) => entity.column,
      (entity, value) => entity.copyWith(column: value as int),
    )),
  ];

  static final List<String> _descriptorPointers = [
    GraphqlSourceLocation.linePointer,
    GraphqlSourceLocation.columnPointer,
  ];

  static final List<String> _descriptorWirePointers = [
    GraphqlSourceLocation.linePointer,
    GraphqlSourceLocation.columnPointer,
  ];

  String get typeName {
    return 'GraphqlSourceLocation';
  }

  List<ZorphyDescriptorField<GraphqlSourceLocation, Object?>> get fields {
    return [
      ZorphyDescriptorField<GraphqlSourceLocation, Object?>(
        'line',
        (entity) => entity.line,
        (entity, value) => entity.copyWith(line: value as int),
      ),
      ZorphyDescriptorField<GraphqlSourceLocation, Object?>(
        'column',
        (entity) => entity.column,
        (entity, value) => entity.copyWith(column: value as int),
      ),
    ];
  }

  Map<String, Object?> toWire(GraphqlSourceLocation entity) {
    return entity.toWire();
  }

  ZorphyBoundaryResult<GraphqlSourceLocation> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
  }) {
    return GraphqlSourceLocation.fromWire(raw, mode: mode);
  }

  ZorphyDescriptorField<GraphqlSourceLocation, Object?>? fieldByPath(
    String jsonPointer,
  ) {
    return _descriptorByPointer(jsonPointer);
  }

  static ZorphyDescriptorField<GraphqlSourceLocation, Object?>?
  _descriptorByPointer(String pointer) {
    final trimmed = pointer.startsWith('/') ? pointer.substring(1) : pointer;
    final tokens = trimmed
        .split('/')
        .map((t) => t.replaceAll('~1', '/').replaceAll('~0', '~'))
        .toList();
    final canonical = '/${tokens.join('/')}';
    for (var i = 0; i < _descriptorAllFields.length; i++) {
      if (_descriptorPointers[i] == canonical ||
          _descriptorWirePointers[i] == canonical) {
        return _descriptorAllFields[i];
      }
    }
    return null;
  }
}
