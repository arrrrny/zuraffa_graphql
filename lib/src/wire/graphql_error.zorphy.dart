// dart format width=80
part of 'graphql_error.dart';

// ignore_for_file: type=lint
final class GraphqlError
    implements ZorphyValueBase, ZorphyBoundedWireEncodable {
  /// Mirrors the spec constructor, so a caller can build this value
  /// where a constant is required — an annotation, a `const` default.
  ///
  /// The parameters are FIELD FORMALS: no collection field is copied, so
  /// a mutable collection handed here becomes this value's contents.
  /// Pass an immutable collection, or use [fromTrusted], which snapshots
  /// every collection it is handed.
  const GraphqlError({
    required this.message,
    this.path = const <Object?>[],
    this.locations = const <GraphqlSourceLocation>[],
    this.extensions = const <String, Object?>{},
  });

  GraphqlError.fromTrusted({
    required this.message,
    List<Object?> path = const <Object?>[],
    List<GraphqlSourceLocation> locations = const <GraphqlSourceLocation>[],
    Map<String, Object?> extensions = const <String, Object?>{},
  }) : path = List<Object?>.unmodifiable(path),
       locations = List<GraphqlSourceLocation>.unmodifiable(locations),
       extensions = Map<String, Object?>.unmodifiable(extensions);

  final String message;

  final List<Object?> path;

  final List<GraphqlSourceLocation> locations;

  final Map<String, Object?> extensions;

  static const GraphqlErrorLenses lenses = GraphqlErrorLenses();

  static const ZorphyValueDescriptor<GraphqlError> descriptor =
      _GraphqlErrorDescriptor._();

  static const String messagePointer = '/message';

  static const String pathPointer = '/path';

  static const String locationsPointer = '/locations';

  static const String extensionsPointer = '/extensions';

  GraphqlErrorCopyWith get copyWith => _GraphqlErrorCopyWith(this);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GraphqlError &&
        this.message == other.message &&
        ZorphyCollections.equals(this.path, other.path) &&
        ZorphyCollections.equals(this.locations, other.locations) &&
        ZorphyCollections.equals(this.extensions, other.extensions);
  }

  @override
  int get hashCode => Object.hashAll([
    message,
    ZorphyCollections.hash(path),
    ZorphyCollections.hash(locations),
    ZorphyCollections.hash(extensions),
  ]);

  @override
  String toString() =>
      'GraphqlError(message: ${message}, path: ${path}, locations: ${locations}, extensions: ${extensions})';

  static ZorphyBoundaryResult<GraphqlError> fromWire(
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
      return BoundaryErr<GraphqlError>(
        targetType: 'GraphqlError',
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
        if (!<String>{
          'message',
          'path',
          'locations',
          'extensions',
        }.contains(key)) {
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
    final Object? raw_message = rawMap['message'];
    final String? _message = _boundaryAs<String>(
      raw_message,
      messagePointer,
      violations,
    );
    final Object? raw_path = rawMap['path'];
    List<Object?>? _path;
    if (rawMap.containsKey('path')) {
      final list_path = _boundaryList(raw_path, pathPointer, violations);
      if (list_path != null) {
        final decoded_path = <Object?>[];
        for (var i = 0; i < list_path.length; i++) {
          final path_path = pathPointer + '[$i]';
          if (list_path[i] == null) {
            decoded_path.add(null);
          } else {
            final element_path = _boundaryAs<Object?>(
              list_path[i],
              path_path,
              violations,
            );
            if (element_path != null) {
              decoded_path.add(element_path);
            }
          }
        }
        _path = decoded_path;
      }
    }
    final Object? raw_locations = rawMap['locations'];
    List<GraphqlSourceLocation>? _locations;
    if (rawMap.containsKey('locations')) {
      final list_locations = _boundaryList(
        raw_locations,
        locationsPointer,
        violations,
      );
      if (list_locations != null) {
        final decoded_locations = <GraphqlSourceLocation>[];
        for (var i = 0; i < list_locations.length; i++) {
          final path_locations = locationsPointer + '[$i]';
          final element_locations = _boundaryObject(
            list_locations[i],
            path_locations,
            violations,
          );
          if (element_locations != null) {
            GraphqlSourceLocation.fromWire(
              element_locations,
              mode: mode,
              depth: depth + 1,
              maxDepth: maxDepth,
            ).fold(
              (value) => decoded_locations.add(value),
              (error) => violations.addAll(
                _boundaryPrefix(error.violations, path_locations),
              ),
            );
          }
        }
        _locations = decoded_locations;
      }
    }
    final Object? raw_extensions = rawMap['extensions'];
    Map<String, Object?>? _extensions;
    if (rawMap.containsKey('extensions')) {
      final map_extensions = _boundaryObject(
        raw_extensions,
        extensionsPointer,
        violations,
      );
      if (map_extensions != null) {
        final decoded_extensions = <String, Object?>{};
        for (final entry in map_extensions.entries) {
          final path_extensions =
              extensionsPointer + '/' + ZorphyPatchWire.pointerToken(entry.key);
          if (map_extensions[entry.key] == null) {
            decoded_extensions[entry.key] = null;
          } else {
            final element_extensions = _boundaryAs<Object?>(
              map_extensions[entry.key],
              path_extensions,
              violations,
            );
            if (element_extensions != null) {
              decoded_extensions[entry.key] = element_extensions;
            }
          }
        }
        _extensions = decoded_extensions;
      }
    }
    if (violations.isNotEmpty) {
      return BoundaryErr<GraphqlError>(
        targetType: 'GraphqlError',
        violations: violations,
      );
    }
    return BoundaryOk<GraphqlError>(
      GraphqlError.fromTrusted(
        message: _message!,
        path: rawMap.containsKey('path') ? _path! : _zorphyDefault_path(),
        locations: rawMap.containsKey('locations')
            ? _locations!
            : _zorphyDefault_locations(),
        extensions: rawMap.containsKey('extensions')
            ? _extensions!
            : _zorphyDefault_extensions(),
      ),
    );
  }

  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) {
    if (depth > maxDepth) {
      throw StateError(
        'max_depth_exceeded: depth $depth > maxDepth $maxDepth while encoding GraphqlError',
      );
    }
    final map = <String, Object?>{};
    map['message'] = this.message;
    map['path'] = this.path;
    map['locations'] = this.locations
        .map((e) => e.toWire(depth: depth + 1, maxDepth: maxDepth))
        .toList();
    map['extensions'] = this.extensions;
    return map;
  }

  static List<Object?> _zorphyDefault_path() {
    return const <Object?>[];
  }

  static List<GraphqlSourceLocation> _zorphyDefault_locations() {
    return const <GraphqlSourceLocation>[];
  }

  static Map<String, Object?> _zorphyDefault_extensions() {
    return const <String, Object?>{};
  }

  static ZorphyBoundaryResult<GraphqlError> fromJson(
    Map<String, dynamic> json,
  ) {
    return GraphqlError.fromWire(json);
  }

  Map<String, dynamic> toJson() {
    return toWire();
  }

  /// Resolves a JSON Pointer into a [ZorphyLens] over [GraphqlError].
  ///
  /// One switch step per segment, so a pointer costs O(depth)
  /// — no regex, no mirrors, no reflective lookup.
  ///
  /// A pointer this node does not carry answers `null`.
  static ZorphyLens<GraphqlError, Object?>? resolvePath(String pointer) {
    return switch (pointer) {
      messagePointer => ZorphyLens<GraphqlError, Object?>(
        path: messagePointer,
        get: (root) => root.message,
        set: (root, value) => root.copyWith(message: value as String),
      ),
      pathPointer => ZorphyLens<GraphqlError, Object?>(
        path: pathPointer,
        get: (root) => root.path,
        set: (root, value) => root.copyWith(path: value as List<Object?>),
      ),
      locationsPointer => ZorphyLens<GraphqlError, Object?>(
        path: locationsPointer,
        get: (root) => root.locations,
        set: (root, value) =>
            root.copyWith(locations: value as List<GraphqlSourceLocation>),
      ),
      extensionsPointer => ZorphyLens<GraphqlError, Object?>(
        path: extensionsPointer,
        get: (root) => root.extensions,
        set: (root, value) =>
            root.copyWith(extensions: value as Map<String, Object?>),
      ),
      _ => null,
    };
  }
}

abstract interface class GraphqlErrorCopyWith {
  GraphqlError call({
    String? message,
    List<Object?>? path,
    List<GraphqlSourceLocation>? locations,
    Map<String, Object?>? extensions,
  });
}

final class _GraphqlErrorCopyWith implements GraphqlErrorCopyWith {
  const _GraphqlErrorCopyWith(this._value);

  final GraphqlError _value;

  @override
  GraphqlError call({
    Object? message,
    Object? path,
    Object? locations,
    Object? extensions,
  }) {
    _value;
    return GraphqlError.fromTrusted(
      message: message == null ? _value.message : message as String,
      path: path == null ? _value.path : path as List<Object?>,
      locations: locations == null
          ? _value.locations
          : locations as List<GraphqlSourceLocation>,
      extensions: extensions == null
          ? _value.extensions
          : extensions as Map<String, Object?>,
    );
  }
}

class GraphqlErrorMockData {
  GraphqlErrorMockData._();

  static GraphqlError single({int seed = 0, int depth = 0}) {
    if (depth > 8) {
      throw UnsupportedError(
        'GraphqlErrorMockData cannot seed a cyclic contract graph: the nested chain is deeper than 8 levels',
      );
    }
    return GraphqlError.fromTrusted(
      message: 'message-${seed}',
      path: [],
      locations: [
        ?GraphqlSourceLocationMockData.maybeSingle(
          seed: seed,
          depth: depth + 1,
        ),
      ],
      extensions: {},
    );
  }

  static GraphqlError? maybeSingle({int seed = 0, int depth = 0}) {
    try {
      return single(seed: seed, depth: depth);
    } on UnsupportedError {
      return null;
    }
  }

  static List<GraphqlError> list({int count = 10}) {
    return List<GraphqlError>.generate(count, (index) => single(seed: index));
  }
}

class GraphqlErrorWireFixtures {
  GraphqlErrorWireFixtures._();

  static Map<String, Object?> validMap({int seed = 0}) {
    return GraphqlErrorMockData.single(seed: seed).toWire();
  }

  static List<Map<String, Object?>> corruptMaps() {
    final base = validMap();
    final maps = <Map<String, Object?>>[];
    maps.add(Map<String, Object?>.of(base)..remove('message'));
    maps.add(Map<String, Object?>.of(base)..['message'] = 12345);
    maps.add(Map<String, Object?>.of(base)..['path'] = 'not-a-list');
    maps.add(Map<String, Object?>.of(base)..['locations'] = 'not-a-list');
    maps.add(Map<String, Object?>.of(base)..['extensions'] = 'not-a-map');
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

List<FieldViolation> _boundaryPrefix(
  List<FieldViolation> violations,
  String path,
) {
  return violations
      .map(
        (violation) => FieldViolation(
          path: path + violation.path,
          expected: violation.expected,
          actual: violation.actual,
          code: violation.code,
        ),
      )
      .toList();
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

Map<String, Object?>? _boundaryObject(
  Object? value,
  String path,
  List<FieldViolation> violations,
) {
  if (value is Map<String, Object?>) {
    return value;
  }
  violations.add(
    FieldViolation(
      path: path,
      expected: 'Map<String, Object?>',
      actual: _boundaryDescribe(value),
    ),
  );
  return null;
}

List<Object?>? _boundaryList(
  Object? value,
  String path,
  List<FieldViolation> violations,
) {
  if (value is List<Object?>) {
    return value;
  }
  if (value is List) {
    return List<Object?>.of(value);
  }
  violations.add(
    FieldViolation(
      path: path,
      expected: 'List<Object?>',
      actual: _boundaryDescribe(value),
    ),
  );
  return null;
}

/// Typed lenses over [GraphqlError] — one per writable field.
///
/// Compose with `then` to reach a nested value:
/// `GraphqlError.lenses.<field>.then(<Nested>.lenses.<leaf>)`.
final class GraphqlErrorLenses {
  const GraphqlErrorLenses();

  ZorphyLens<GraphqlError, String> get message =>
      const ZorphyLens<GraphqlError, String>(
        path: GraphqlError.messagePointer,
        get: _getMessage,
        set: _setMessage,
      );

  static String _getMessage(GraphqlError root) => root.message;

  static GraphqlError _setMessage(GraphqlError root, String value) =>
      root.copyWith(message: value);

  ZorphyLens<GraphqlError, List<Object?>> get path =>
      const ZorphyLens<GraphqlError, List<Object?>>(
        path: GraphqlError.pathPointer,
        get: _getPath,
        set: _setPath,
      );

  static List<Object?> _getPath(GraphqlError root) => root.path;

  static GraphqlError _setPath(GraphqlError root, List<Object?> value) =>
      root.copyWith(path: value);

  ZorphyLens<GraphqlError, List<GraphqlSourceLocation>> get locations =>
      const ZorphyLens<GraphqlError, List<GraphqlSourceLocation>>(
        path: GraphqlError.locationsPointer,
        get: _getLocations,
        set: _setLocations,
      );

  static List<GraphqlSourceLocation> _getLocations(GraphqlError root) =>
      root.locations;

  static GraphqlError _setLocations(
    GraphqlError root,
    List<GraphqlSourceLocation> value,
  ) => root.copyWith(locations: value);

  ZorphyLens<GraphqlError, Map<String, Object?>> get extensions =>
      const ZorphyLens<GraphqlError, Map<String, Object?>>(
        path: GraphqlError.extensionsPointer,
        get: _getExtensions,
        set: _setExtensions,
      );

  static Map<String, Object?> _getExtensions(GraphqlError root) =>
      root.extensions;

  static GraphqlError _setExtensions(
    GraphqlError root,
    Map<String, Object?> value,
  ) => root.copyWith(extensions: value);
}

/// Typed field descriptors over [GraphqlError] — one
/// `ZorphyField` per payload field, inherited fields
/// included (issue #247).
///
/// Query with the predicate methods, sort with `asc` /
/// `desc`, resolve wire pointers through
/// `GraphqlErrorFields.all`.
abstract final class GraphqlErrorFields {
  static const ZorphyField<GraphqlError, String> message =
      ZorphyField<GraphqlError, String>(
        name: 'message',
        jsonKey: 'message',
        pointer: GraphqlError.messagePointer,
        get: _getMessage,
        set: _setMessage,
      );

  static const ZorphyField<GraphqlError, List<Object?>> path =
      ZorphyField<GraphqlError, List<Object?>>(
        name: 'path',
        jsonKey: 'path',
        pointer: GraphqlError.pathPointer,
        get: _getPath,
        set: _setPath,
      );

  static const ZorphyField<GraphqlError, List<GraphqlSourceLocation>>
  locations = ZorphyField<GraphqlError, List<GraphqlSourceLocation>>(
    name: 'locations',
    jsonKey: 'locations',
    pointer: GraphqlError.locationsPointer,
    get: _getLocations,
    set: _setLocations,
  );

  static const ZorphyField<GraphqlError, Map<String, Object?>> extensions =
      ZorphyField<GraphqlError, Map<String, Object?>>(
        name: 'extensions',
        jsonKey: 'extensions',
        pointer: GraphqlError.extensionsPointer,
        get: _getExtensions,
        set: _setExtensions,
      );

  static final List<ZorphyField<GraphqlError, Object?>> all = List.unmodifiable(
    [message.asObject, path.asObject, locations.asObject, extensions.asObject],
  );

  static String _getMessage(GraphqlError root) => root.message;

  static GraphqlError _setMessage(GraphqlError root, String value) =>
      root.copyWith(message: value);

  static List<Object?> _getPath(GraphqlError root) => root.path;

  static GraphqlError _setPath(GraphqlError root, List<Object?> value) =>
      root.copyWith(path: value);

  static List<GraphqlSourceLocation> _getLocations(GraphqlError root) =>
      root.locations;

  static GraphqlError _setLocations(
    GraphqlError root,
    List<GraphqlSourceLocation> value,
  ) => root.copyWith(locations: value);

  static Map<String, Object?> _getExtensions(GraphqlError root) =>
      root.extensions;

  static GraphqlError _setExtensions(
    GraphqlError root,
    Map<String, Object?> value,
  ) => root.copyWith(extensions: value);
}

/// The reflection-free value descriptor for [GraphqlError] (arrrrny/zorphy#1167).
final class _GraphqlErrorDescriptor
    implements ZorphyValueDescriptor<GraphqlError> {
  const _GraphqlErrorDescriptor._();

  static final List<ZorphyDescriptorField<GraphqlError, Object?>>
  _descriptorAllFields = [
    (ZorphyDescriptorField<GraphqlError, Object?>(
      'message',
      (entity) => entity.message,
      (entity, value) => entity.copyWith(message: value as String),
    )),
    (ZorphyDescriptorField<GraphqlError, Object?>(
      'path',
      (entity) => entity.path,
      (entity, value) => entity.copyWith(path: value as List<Object?>),
    )),
    (ZorphyDescriptorField<GraphqlError, Object?>(
      'locations',
      (entity) => entity.locations,
      (entity, value) =>
          entity.copyWith(locations: value as List<GraphqlSourceLocation>),
    )),
    (ZorphyDescriptorField<GraphqlError, Object?>(
      'extensions',
      (entity) => entity.extensions,
      (entity, value) =>
          entity.copyWith(extensions: value as Map<String, Object?>),
    )),
  ];

  static final List<String> _descriptorPointers = [
    GraphqlError.messagePointer,
    GraphqlError.pathPointer,
    GraphqlError.locationsPointer,
    GraphqlError.extensionsPointer,
  ];

  static final List<String> _descriptorWirePointers = [
    GraphqlError.messagePointer,
    GraphqlError.pathPointer,
    GraphqlError.locationsPointer,
    GraphqlError.extensionsPointer,
  ];

  String get typeName {
    return 'GraphqlError';
  }

  List<ZorphyDescriptorField<GraphqlError, Object?>> get fields {
    return [
      ZorphyDescriptorField<GraphqlError, Object?>(
        'message',
        (entity) => entity.message,
        (entity, value) => entity.copyWith(message: value as String),
      ),
      ZorphyDescriptorField<GraphqlError, Object?>(
        'path',
        (entity) => entity.path,
        (entity, value) => entity.copyWith(path: value as List<Object?>),
      ),
      ZorphyDescriptorField<GraphqlError, Object?>(
        'locations',
        (entity) => entity.locations,
        (entity, value) =>
            entity.copyWith(locations: value as List<GraphqlSourceLocation>),
      ),
      ZorphyDescriptorField<GraphqlError, Object?>(
        'extensions',
        (entity) => entity.extensions,
        (entity, value) =>
            entity.copyWith(extensions: value as Map<String, Object?>),
      ),
    ];
  }

  Map<String, Object?> toWire(GraphqlError entity) {
    return entity.toWire();
  }

  ZorphyBoundaryResult<GraphqlError> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
  }) {
    return GraphqlError.fromWire(raw, mode: mode);
  }

  ZorphyDescriptorField<GraphqlError, Object?>? fieldByPath(
    String jsonPointer,
  ) {
    return _descriptorByPointer(jsonPointer);
  }

  static ZorphyDescriptorField<GraphqlError, Object?>? _descriptorByPointer(
    String pointer,
  ) {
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
