// dart format width=80
part of 'graphql_upload.dart';

// ignore_for_file: type=lint
final class GraphqlUpload
    implements ZorphyValueBase, ZorphyBoundedWireEncodable {
  /// Mirrors the spec constructor, so a caller can build this value
  /// where a constant is required — an annotation, a `const` default.
  ///
  /// The parameters are FIELD FORMALS: no collection field is copied, so
  /// a mutable collection handed here becomes this value's contents.
  /// Pass an immutable collection, or use [fromTrusted], which snapshots
  /// every collection it is handed.
  const GraphqlUpload({
    required this.path,
    required this.bytes,
    this.filename = 'file',
  });

  GraphqlUpload.fromTrusted({
    required this.path,
    required List<int> bytes,
    this.filename = 'file',
  }) : bytes = List<int>.unmodifiable(bytes);

  final String path;

  final List<int> bytes;

  final String filename;

  static const GraphqlUploadLenses lenses = GraphqlUploadLenses();

  static const ZorphyValueDescriptor<GraphqlUpload> descriptor =
      _GraphqlUploadDescriptor._();

  static const String pathPointer = '/path';

  static const String bytesPointer = '/bytes';

  static const String filenamePointer = '/filename';

  GraphqlUploadCopyWith get copyWith => _GraphqlUploadCopyWith(this);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GraphqlUpload &&
        this.path == other.path &&
        ZorphyCollections.equals(this.bytes, other.bytes) &&
        this.filename == other.filename;
  }

  @override
  int get hashCode =>
      Object.hashAll([path, ZorphyCollections.hash(bytes), filename]);

  @override
  String toString() =>
      'GraphqlUpload(path: ${path}, bytes: ${bytes}, filename: ${filename})';

  static ZorphyBoundaryResult<GraphqlUpload> fromWire(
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
      return BoundaryErr<GraphqlUpload>(
        targetType: 'GraphqlUpload',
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
        if (!<String>{'path', 'bytes', 'filename'}.contains(key)) {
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
    final Object? raw_path = rawMap['path'];
    final String? _path = _boundaryAs<String>(
      raw_path,
      pathPointer,
      violations,
    );
    final Object? raw_bytes = rawMap['bytes'];
    List<int>? _bytes;
    final list_bytes = _boundaryList(raw_bytes, bytesPointer, violations);
    if (list_bytes != null) {
      final decoded_bytes = <int>[];
      for (var i = 0; i < list_bytes.length; i++) {
        final path_bytes = bytesPointer + '[$i]';
        final element_bytes = _boundaryAs<int>(
          list_bytes[i],
          path_bytes,
          violations,
        );
        if (element_bytes != null) {
          decoded_bytes.add(element_bytes);
        }
      }
      _bytes = decoded_bytes;
    }
    final Object? raw_filename = rawMap['filename'];
    String? _filename;
    if (rawMap.containsKey('filename')) {
      _filename = _boundaryAs<String>(
        raw_filename,
        filenamePointer,
        violations,
      );
    }
    if (violations.isNotEmpty) {
      return BoundaryErr<GraphqlUpload>(
        targetType: 'GraphqlUpload',
        violations: violations,
      );
    }
    return BoundaryOk<GraphqlUpload>(
      GraphqlUpload.fromTrusted(
        path: _path!,
        bytes: _bytes!,
        filename: rawMap.containsKey('filename')
            ? _filename!
            : _zorphyDefault_filename(),
      ),
    );
  }

  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) {
    if (depth > maxDepth) {
      throw StateError(
        'max_depth_exceeded: depth $depth > maxDepth $maxDepth while encoding GraphqlUpload',
      );
    }
    final map = <String, Object?>{};
    map['path'] = this.path;
    map['bytes'] = this.bytes;
    map['filename'] = this.filename;
    return map;
  }

  static String _zorphyDefault_filename() {
    return 'file';
  }

  static ZorphyBoundaryResult<GraphqlUpload> fromJson(
    Map<String, dynamic> json,
  ) {
    return GraphqlUpload.fromWire(json);
  }

  Map<String, dynamic> toJson() {
    return toWire();
  }

  /// Resolves a JSON Pointer into a [ZorphyLens] over [GraphqlUpload].
  ///
  /// One switch step per segment, so a pointer costs O(depth)
  /// — no regex, no mirrors, no reflective lookup.
  ///
  /// A pointer this node does not carry answers `null`.
  static ZorphyLens<GraphqlUpload, Object?>? resolvePath(String pointer) {
    return switch (pointer) {
      pathPointer => ZorphyLens<GraphqlUpload, Object?>(
        path: pathPointer,
        get: (root) => root.path,
        set: (root, value) => root.copyWith(path: value as String),
      ),
      bytesPointer => ZorphyLens<GraphqlUpload, Object?>(
        path: bytesPointer,
        get: (root) => root.bytes,
        set: (root, value) => root.copyWith(bytes: value as List<int>),
      ),
      filenamePointer => ZorphyLens<GraphqlUpload, Object?>(
        path: filenamePointer,
        get: (root) => root.filename,
        set: (root, value) => root.copyWith(filename: value as String),
      ),
      _ => null,
    };
  }
}

abstract interface class GraphqlUploadCopyWith {
  GraphqlUpload call({String? path, List<int>? bytes, String? filename});
}

final class _GraphqlUploadCopyWith implements GraphqlUploadCopyWith {
  const _GraphqlUploadCopyWith(this._value);

  final GraphqlUpload _value;

  @override
  GraphqlUpload call({Object? path, Object? bytes, Object? filename}) {
    _value;
    return GraphqlUpload.fromTrusted(
      path: path == null ? _value.path : path as String,
      bytes: bytes == null ? _value.bytes : bytes as List<int>,
      filename: filename == null ? _value.filename : filename as String,
    );
  }
}

class GraphqlUploadMockData {
  GraphqlUploadMockData._();

  static GraphqlUpload single({int seed = 0, int depth = 0}) {
    return GraphqlUpload.fromTrusted(
      path: 'path-${seed}',
      bytes: [seed % 97 + 491],
      filename: 'filename-${seed}',
    );
  }

  static GraphqlUpload? maybeSingle({int seed = 0, int depth = 0}) {
    try {
      return single(seed: seed, depth: depth);
    } on UnsupportedError {
      return null;
    }
  }

  static List<GraphqlUpload> list({int count = 10}) {
    return List<GraphqlUpload>.generate(count, (index) => single(seed: index));
  }
}

class GraphqlUploadWireFixtures {
  GraphqlUploadWireFixtures._();

  static Map<String, Object?> validMap({int seed = 0}) {
    return GraphqlUploadMockData.single(seed: seed).toWire();
  }

  static List<Map<String, Object?>> corruptMaps() {
    final base = validMap();
    final maps = <Map<String, Object?>>[];
    maps.add(Map<String, Object?>.of(base)..remove('path'));
    maps.add(Map<String, Object?>.of(base)..['path'] = 12345);
    maps.add(Map<String, Object?>.of(base)..remove('bytes'));
    maps.add(Map<String, Object?>.of(base)..['bytes'] = 'not-a-list');
    maps.add(Map<String, Object?>.of(base)..['filename'] = 12345);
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

/// Typed lenses over [GraphqlUpload] — one per writable field.
///
/// Compose with `then` to reach a nested value:
/// `GraphqlUpload.lenses.<field>.then(<Nested>.lenses.<leaf>)`.
final class GraphqlUploadLenses {
  const GraphqlUploadLenses();

  ZorphyLens<GraphqlUpload, String> get path =>
      const ZorphyLens<GraphqlUpload, String>(
        path: GraphqlUpload.pathPointer,
        get: _getPath,
        set: _setPath,
      );

  static String _getPath(GraphqlUpload root) => root.path;

  static GraphqlUpload _setPath(GraphqlUpload root, String value) =>
      root.copyWith(path: value);

  ZorphyLens<GraphqlUpload, List<int>> get bytes =>
      const ZorphyLens<GraphqlUpload, List<int>>(
        path: GraphqlUpload.bytesPointer,
        get: _getBytes,
        set: _setBytes,
      );

  static List<int> _getBytes(GraphqlUpload root) => root.bytes;

  static GraphqlUpload _setBytes(GraphqlUpload root, List<int> value) =>
      root.copyWith(bytes: value);

  ZorphyLens<GraphqlUpload, String> get filename =>
      const ZorphyLens<GraphqlUpload, String>(
        path: GraphqlUpload.filenamePointer,
        get: _getFilename,
        set: _setFilename,
      );

  static String _getFilename(GraphqlUpload root) => root.filename;

  static GraphqlUpload _setFilename(GraphqlUpload root, String value) =>
      root.copyWith(filename: value);
}

/// Typed field descriptors over [GraphqlUpload] — one
/// `ZorphyField` per payload field, inherited fields
/// included (issue #247).
///
/// Query with the predicate methods, sort with `asc` /
/// `desc`, resolve wire pointers through
/// `GraphqlUploadFields.all`.
abstract final class GraphqlUploadFields {
  static const ZorphyField<GraphqlUpload, String> path =
      ZorphyField<GraphqlUpload, String>(
        name: 'path',
        jsonKey: 'path',
        pointer: GraphqlUpload.pathPointer,
        get: _getPath,
        set: _setPath,
      );

  static const ZorphyField<GraphqlUpload, List<int>> bytes =
      ZorphyField<GraphqlUpload, List<int>>(
        name: 'bytes',
        jsonKey: 'bytes',
        pointer: GraphqlUpload.bytesPointer,
        get: _getBytes,
        set: _setBytes,
      );

  static const ZorphyField<GraphqlUpload, String> filename =
      ZorphyField<GraphqlUpload, String>(
        name: 'filename',
        jsonKey: 'filename',
        pointer: GraphqlUpload.filenamePointer,
        get: _getFilename,
        set: _setFilename,
      );

  static final List<ZorphyField<GraphqlUpload, Object?>> all =
      List.unmodifiable([path.asObject, bytes.asObject, filename.asObject]);

  static String _getPath(GraphqlUpload root) => root.path;

  static GraphqlUpload _setPath(GraphqlUpload root, String value) =>
      root.copyWith(path: value);

  static List<int> _getBytes(GraphqlUpload root) => root.bytes;

  static GraphqlUpload _setBytes(GraphqlUpload root, List<int> value) =>
      root.copyWith(bytes: value);

  static String _getFilename(GraphqlUpload root) => root.filename;

  static GraphqlUpload _setFilename(GraphqlUpload root, String value) =>
      root.copyWith(filename: value);
}

/// The reflection-free value descriptor for [GraphqlUpload] (arrrrny/zorphy#1167).
final class _GraphqlUploadDescriptor
    implements ZorphyValueDescriptor<GraphqlUpload> {
  const _GraphqlUploadDescriptor._();

  static final List<ZorphyDescriptorField<GraphqlUpload, Object?>>
  _descriptorAllFields = [
    (ZorphyDescriptorField<GraphqlUpload, Object?>(
      'path',
      (entity) => entity.path,
      (entity, value) => entity.copyWith(path: value as String),
    )),
    (ZorphyDescriptorField<GraphqlUpload, Object?>(
      'bytes',
      (entity) => entity.bytes,
      (entity, value) => entity.copyWith(bytes: value as List<int>),
    )),
    (ZorphyDescriptorField<GraphqlUpload, Object?>(
      'filename',
      (entity) => entity.filename,
      (entity, value) => entity.copyWith(filename: value as String),
    )),
  ];

  static final List<String> _descriptorPointers = [
    GraphqlUpload.pathPointer,
    GraphqlUpload.bytesPointer,
    GraphqlUpload.filenamePointer,
  ];

  static final List<String> _descriptorWirePointers = [
    GraphqlUpload.pathPointer,
    GraphqlUpload.bytesPointer,
    GraphqlUpload.filenamePointer,
  ];

  String get typeName {
    return 'GraphqlUpload';
  }

  List<ZorphyDescriptorField<GraphqlUpload, Object?>> get fields {
    return [
      ZorphyDescriptorField<GraphqlUpload, Object?>(
        'path',
        (entity) => entity.path,
        (entity, value) => entity.copyWith(path: value as String),
      ),
      ZorphyDescriptorField<GraphqlUpload, Object?>(
        'bytes',
        (entity) => entity.bytes,
        (entity, value) => entity.copyWith(bytes: value as List<int>),
      ),
      ZorphyDescriptorField<GraphqlUpload, Object?>(
        'filename',
        (entity) => entity.filename,
        (entity, value) => entity.copyWith(filename: value as String),
      ),
    ];
  }

  Map<String, Object?> toWire(GraphqlUpload entity) {
    return entity.toWire();
  }

  ZorphyBoundaryResult<GraphqlUpload> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
  }) {
    return GraphqlUpload.fromWire(raw, mode: mode);
  }

  ZorphyDescriptorField<GraphqlUpload, Object?>? fieldByPath(
    String jsonPointer,
  ) {
    return _descriptorByPointer(jsonPointer);
  }

  static ZorphyDescriptorField<GraphqlUpload, Object?>? _descriptorByPointer(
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
