// dart format width=80
part of 'graphql_response.dart';

// ignore_for_file: type=lint
final class _ZorphyCopyWithSentinel {
  const _ZorphyCopyWithSentinel();
}

const Object _sentinel = _ZorphyCopyWithSentinel();
bool _zorphyCopyWithIdentical(Object? a, Object? b) {
  return identical(a, b);
}

final class GraphqlWireResponse
    implements ZorphyValueBase, ZorphyBoundedWireEncodable {
  /// Mirrors the spec constructor, so a caller can build this value
  /// where a constant is required — an annotation, a `const` default.
  ///
  /// The parameters are FIELD FORMALS: no collection field is copied, so
  /// a mutable collection handed here becomes this value's contents.
  /// Pass an immutable collection, or use [fromTrusted], which snapshots
  /// every collection it is handed.
  const GraphqlWireResponse({
    this.data,
    this.errors = const <GraphqlError>[],
    this.extensions = const <String, Object?>{},
    this.headers = const <String, String>{},
    this.statusCode,
  });

  GraphqlWireResponse.fromTrusted({
    Map<String, Object?>? data,
    List<GraphqlError> errors = const <GraphqlError>[],
    Map<String, Object?> extensions = const <String, Object?>{},
    Map<String, String> headers = const <String, String>{},
    this.statusCode,
  }) : data = data == null ? null : Map<String, Object?>.unmodifiable(data),
       errors = List<GraphqlError>.unmodifiable(errors),
       extensions = Map<String, Object?>.unmodifiable(extensions),
       headers = Map<String, String>.unmodifiable(headers);

  final Map<String, Object?>? data;

  final List<GraphqlError> errors;

  final Map<String, Object?> extensions;

  final Map<String, String> headers;

  final int? statusCode;

  static const GraphqlWireResponseLenses lenses = GraphqlWireResponseLenses();

  static const ZorphyValueDescriptor<GraphqlWireResponse> descriptor =
      _GraphqlWireResponseDescriptor._();

  static const String dataPointer = '/data';

  static const String errorsPointer = '/errors';

  static const String extensionsPointer = '/extensions';

  static const String headersPointer = '/headers';

  static const String statusCodePointer = '/statusCode';

  GraphqlWireResponseCopyWith get copyWith =>
      _GraphqlWireResponseCopyWith(this);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GraphqlWireResponse &&
        ZorphyCollections.equals(this.data, other.data) &&
        ZorphyCollections.equals(this.errors, other.errors) &&
        ZorphyCollections.equals(this.extensions, other.extensions) &&
        ZorphyCollections.equals(this.headers, other.headers) &&
        this.statusCode == other.statusCode;
  }

  @override
  int get hashCode => Object.hashAll([
    ZorphyCollections.hash(data),
    ZorphyCollections.hash(errors),
    ZorphyCollections.hash(extensions),
    ZorphyCollections.hash(headers),
    statusCode,
  ]);

  @override
  String toString() =>
      'GraphqlWireResponse(data: ${data}, errors: ${errors}, extensions: ${extensions}, headers: ${headers}, statusCode: ${statusCode})';

  static ZorphyBoundaryResult<GraphqlWireResponse> fromWire(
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
      return BoundaryErr<GraphqlWireResponse>(
        targetType: 'GraphqlWireResponse',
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
        if (!<String>{'data', 'errors', 'extensions'}.contains(key)) {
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
    final Object? raw_data = rawMap['data'];
    Map<String, Object?>? _data;
    if (raw_data != null) {
      final map_data = _boundaryObject(raw_data, dataPointer, violations);
      if (map_data != null) {
        final decoded_data = <String, Object?>{};
        for (final entry in map_data.entries) {
          final path_data =
              dataPointer + '/' + ZorphyPatchWire.pointerToken(entry.key);
          if (map_data[entry.key] == null) {
            decoded_data[entry.key] = null;
          } else {
            final element_data = _boundaryAs<Object?>(
              map_data[entry.key],
              path_data,
              violations,
            );
            if (element_data != null) {
              decoded_data[entry.key] = element_data;
            }
          }
        }
        _data = decoded_data;
      }
    }
    final Object? raw_errors = rawMap['errors'];
    List<GraphqlError>? _errors;
    if (rawMap.containsKey('errors')) {
      final list_errors = _boundaryList(raw_errors, errorsPointer, violations);
      if (list_errors != null) {
        final decoded_errors = <GraphqlError>[];
        for (var i = 0; i < list_errors.length; i++) {
          final path_errors = errorsPointer + '[$i]';
          final element_errors = _boundaryObject(
            list_errors[i],
            path_errors,
            violations,
          );
          if (element_errors != null) {
            GraphqlError.fromWire(
              element_errors,
              mode: mode,
              depth: depth + 1,
              maxDepth: maxDepth,
            ).fold(
              (value) => decoded_errors.add(value),
              (error) => violations.addAll(
                _boundaryPrefix(error.violations, path_errors),
              ),
            );
          }
        }
        _errors = decoded_errors;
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
      return BoundaryErr<GraphqlWireResponse>(
        targetType: 'GraphqlWireResponse',
        violations: violations,
      );
    }
    return BoundaryOk<GraphqlWireResponse>(
      GraphqlWireResponse.fromTrusted(
        data: _data,
        errors: rawMap.containsKey('errors')
            ? _errors!
            : _zorphyDefault_errors(),
        extensions: rawMap.containsKey('extensions')
            ? _extensions!
            : _zorphyDefault_extensions(),
        headers: _zorphyDefault_headers(),
        statusCode: null,
      ),
    );
  }

  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) {
    if (depth > maxDepth) {
      throw StateError(
        'max_depth_exceeded: depth $depth > maxDepth $maxDepth while encoding GraphqlWireResponse',
      );
    }
    final map = <String, Object?>{};
    final _data = this.data;
    if (_data != null) {
      map['data'] = _data;
    }
    map['errors'] = this.errors
        .map((e) => e.toWire(depth: depth + 1, maxDepth: maxDepth))
        .toList();
    map['extensions'] = this.extensions;
    return map;
  }

  static List<GraphqlError> _zorphyDefault_errors() {
    return const <GraphqlError>[];
  }

  static Map<String, Object?> _zorphyDefault_extensions() {
    return const <String, Object?>{};
  }

  static Map<String, String> _zorphyDefault_headers() {
    return const <String, String>{};
  }

  static ZorphyBoundaryResult<GraphqlWireResponse> fromJson(
    Map<String, dynamic> json,
  ) {
    return GraphqlWireResponse.fromWire(json);
  }

  Map<String, dynamic> toJson() {
    return toWire();
  }

  /// Resolves a JSON Pointer into a [ZorphyLens] over [GraphqlWireResponse].
  ///
  /// One switch step per segment, so a pointer costs O(depth)
  /// — no regex, no mirrors, no reflective lookup.
  ///
  /// A pointer this node does not carry answers `null`.
  static ZorphyLens<GraphqlWireResponse, Object?>? resolvePath(String pointer) {
    return switch (pointer) {
      dataPointer => ZorphyLens<GraphqlWireResponse, Object?>(
        path: dataPointer,
        get: (root) => root.data,
        set: (root, value) =>
            root.copyWith(data: value as Map<String, Object?>?),
      ),
      errorsPointer => ZorphyLens<GraphqlWireResponse, Object?>(
        path: errorsPointer,
        get: (root) => root.errors,
        set: (root, value) =>
            root.copyWith(errors: value as List<GraphqlError>),
      ),
      extensionsPointer => ZorphyLens<GraphqlWireResponse, Object?>(
        path: extensionsPointer,
        get: (root) => root.extensions,
        set: (root, value) =>
            root.copyWith(extensions: value as Map<String, Object?>),
      ),
      headersPointer => ZorphyLens<GraphqlWireResponse, Object?>(
        path: headersPointer,
        get: (root) => root.headers,
        set: (root, value) =>
            root.copyWith(headers: value as Map<String, String>),
      ),
      statusCodePointer => ZorphyLens<GraphqlWireResponse, Object?>(
        path: statusCodePointer,
        get: (root) => root.statusCode,
        set: (root, value) => root.copyWith(statusCode: value as int?),
      ),
      _ => null,
    };
  }
}

abstract interface class GraphqlWireResponseCopyWith {
  GraphqlWireResponse call({
    Object? data = _sentinel,
    List<GraphqlError>? errors,
    Map<String, Object?>? extensions,
    Map<String, String>? headers,
    Object? statusCode = _sentinel,
  });
}

final class _GraphqlWireResponseCopyWith
    implements GraphqlWireResponseCopyWith {
  const _GraphqlWireResponseCopyWith(this._value);

  final GraphqlWireResponse _value;

  @override
  GraphqlWireResponse call({
    Object? data = _sentinel,
    Object? errors,
    Object? extensions,
    Object? headers,
    Object? statusCode = _sentinel,
  }) {
    _value;
    return GraphqlWireResponse.fromTrusted(
      data: _zorphyCopyWithIdentical(data, _sentinel)
          ? _value.data
          : data as Map<String, Object?>?,
      errors: errors == null ? _value.errors : errors as List<GraphqlError>,
      extensions: extensions == null
          ? _value.extensions
          : extensions as Map<String, Object?>,
      headers: headers == null
          ? _value.headers
          : headers as Map<String, String>,
      statusCode: _zorphyCopyWithIdentical(statusCode, _sentinel)
          ? _value.statusCode
          : statusCode as int?,
    );
  }
}

class GraphqlWireResponseMockData {
  GraphqlWireResponseMockData._();

  static GraphqlWireResponse single({int seed = 0, int depth = 0}) {
    if (depth > 8) {
      throw UnsupportedError(
        'GraphqlWireResponseMockData cannot seed a cyclic contract graph: the nested chain is deeper than 8 levels',
      );
    }
    return GraphqlWireResponse.fromTrusted(
      data: {},
      errors: [?GraphqlErrorMockData.maybeSingle(seed: seed, depth: depth + 1)],
      extensions: {},
      headers: {'headers-${seed}': 'headers-${seed}'},
      statusCode: seed % 97 + 535,
    );
  }

  static GraphqlWireResponse? maybeSingle({int seed = 0, int depth = 0}) {
    try {
      return single(seed: seed, depth: depth);
    } on UnsupportedError {
      return null;
    }
  }

  static List<GraphqlWireResponse> list({int count = 10}) {
    return List<GraphqlWireResponse>.generate(
      count,
      (index) => single(seed: index),
    );
  }
}

class GraphqlWireResponseWireFixtures {
  GraphqlWireResponseWireFixtures._();

  static Map<String, Object?> validMap({int seed = 0}) {
    return GraphqlWireResponseMockData.single(seed: seed).toWire();
  }

  static List<Map<String, Object?>> corruptMaps() {
    final base = validMap();
    final maps = <Map<String, Object?>>[];
    maps.add(Map<String, Object?>.of(base)..['data'] = 'not-a-map');
    maps.add(Map<String, Object?>.of(base)..['errors'] = 'not-a-list');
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

/// Typed lenses over [GraphqlWireResponse] — one per writable field.
///
/// Compose with `then` to reach a nested value:
/// `GraphqlWireResponse.lenses.<field>.then(<Nested>.lenses.<leaf>)`.
final class GraphqlWireResponseLenses {
  const GraphqlWireResponseLenses();

  ZorphyLens<GraphqlWireResponse, Map<String, Object?>?> get data =>
      const ZorphyLens<GraphqlWireResponse, Map<String, Object?>?>(
        path: GraphqlWireResponse.dataPointer,
        get: _getData,
        set: _setData,
      );

  static Map<String, Object?>? _getData(GraphqlWireResponse root) => root.data;

  static GraphqlWireResponse _setData(
    GraphqlWireResponse root,
    Map<String, Object?>? value,
  ) => root.copyWith(data: value);

  ZorphyLens<GraphqlWireResponse, List<GraphqlError>> get errors =>
      const ZorphyLens<GraphqlWireResponse, List<GraphqlError>>(
        path: GraphqlWireResponse.errorsPointer,
        get: _getErrors,
        set: _setErrors,
      );

  static List<GraphqlError> _getErrors(GraphqlWireResponse root) => root.errors;

  static GraphqlWireResponse _setErrors(
    GraphqlWireResponse root,
    List<GraphqlError> value,
  ) => root.copyWith(errors: value);

  ZorphyLens<GraphqlWireResponse, Map<String, Object?>> get extensions =>
      const ZorphyLens<GraphqlWireResponse, Map<String, Object?>>(
        path: GraphqlWireResponse.extensionsPointer,
        get: _getExtensions,
        set: _setExtensions,
      );

  static Map<String, Object?> _getExtensions(GraphqlWireResponse root) =>
      root.extensions;

  static GraphqlWireResponse _setExtensions(
    GraphqlWireResponse root,
    Map<String, Object?> value,
  ) => root.copyWith(extensions: value);

  ZorphyLens<GraphqlWireResponse, Map<String, String>> get headers =>
      const ZorphyLens<GraphqlWireResponse, Map<String, String>>(
        path: GraphqlWireResponse.headersPointer,
        get: _getHeaders,
        set: _setHeaders,
      );

  static Map<String, String> _getHeaders(GraphqlWireResponse root) =>
      root.headers;

  static GraphqlWireResponse _setHeaders(
    GraphqlWireResponse root,
    Map<String, String> value,
  ) => root.copyWith(headers: value);

  ZorphyLens<GraphqlWireResponse, int?> get statusCode =>
      const ZorphyLens<GraphqlWireResponse, int?>(
        path: GraphqlWireResponse.statusCodePointer,
        get: _getStatusCode,
        set: _setStatusCode,
      );

  static int? _getStatusCode(GraphqlWireResponse root) => root.statusCode;

  static GraphqlWireResponse _setStatusCode(
    GraphqlWireResponse root,
    int? value,
  ) => root.copyWith(statusCode: value);
}

/// Typed field descriptors over [GraphqlWireResponse] — one
/// `ZorphyField` per payload field, inherited fields
/// included (issue #247).
///
/// Query with the predicate methods, sort with `asc` /
/// `desc`, resolve wire pointers through
/// `GraphqlWireResponseFields.all`.
abstract final class GraphqlWireResponseFields {
  static const ZorphyField<GraphqlWireResponse, Map<String, Object?>?> data =
      ZorphyField<GraphqlWireResponse, Map<String, Object?>?>(
        name: 'data',
        jsonKey: 'data',
        pointer: GraphqlWireResponse.dataPointer,
        get: _getData,
        set: _setData,
      );

  static const ZorphyField<GraphqlWireResponse, List<GraphqlError>> errors =
      ZorphyField<GraphqlWireResponse, List<GraphqlError>>(
        name: 'errors',
        jsonKey: 'errors',
        pointer: GraphqlWireResponse.errorsPointer,
        get: _getErrors,
        set: _setErrors,
      );

  static const ZorphyField<GraphqlWireResponse, Map<String, Object?>>
  extensions = ZorphyField<GraphqlWireResponse, Map<String, Object?>>(
    name: 'extensions',
    jsonKey: 'extensions',
    pointer: GraphqlWireResponse.extensionsPointer,
    get: _getExtensions,
    set: _setExtensions,
  );

  static const ZorphyField<GraphqlWireResponse, Map<String, String>> headers =
      ZorphyField<GraphqlWireResponse, Map<String, String>>(
        name: 'headers',
        jsonKey: 'headers',
        pointer: GraphqlWireResponse.headersPointer,
        ignore: true,
        get: _getHeaders,
        set: _setHeaders,
      );

  static const ZorphyField<GraphqlWireResponse, int?> statusCode =
      ZorphyField<GraphqlWireResponse, int?>(
        name: 'statusCode',
        jsonKey: 'statusCode',
        pointer: GraphqlWireResponse.statusCodePointer,
        ignore: true,
        get: _getStatusCode,
        set: _setStatusCode,
      );

  static final List<ZorphyField<GraphqlWireResponse, Object?>> all =
      List.unmodifiable([
        data.asObject,
        errors.asObject,
        extensions.asObject,
        headers.asObject,
        statusCode.asObject,
      ]);

  static Map<String, Object?>? _getData(GraphqlWireResponse root) => root.data;

  static GraphqlWireResponse _setData(
    GraphqlWireResponse root,
    Map<String, Object?>? value,
  ) => root.copyWith(data: value);

  static List<GraphqlError> _getErrors(GraphqlWireResponse root) => root.errors;

  static GraphqlWireResponse _setErrors(
    GraphqlWireResponse root,
    List<GraphqlError> value,
  ) => root.copyWith(errors: value);

  static Map<String, Object?> _getExtensions(GraphqlWireResponse root) =>
      root.extensions;

  static GraphqlWireResponse _setExtensions(
    GraphqlWireResponse root,
    Map<String, Object?> value,
  ) => root.copyWith(extensions: value);

  static Map<String, String> _getHeaders(GraphqlWireResponse root) =>
      root.headers;

  static GraphqlWireResponse _setHeaders(
    GraphqlWireResponse root,
    Map<String, String> value,
  ) => root.copyWith(headers: value);

  static int? _getStatusCode(GraphqlWireResponse root) => root.statusCode;

  static GraphqlWireResponse _setStatusCode(
    GraphqlWireResponse root,
    int? value,
  ) => root.copyWith(statusCode: value);
}

/// The reflection-free value descriptor for [GraphqlWireResponse] (arrrrny/zorphy#1167).
final class _GraphqlWireResponseDescriptor
    implements ZorphyValueDescriptor<GraphqlWireResponse> {
  const _GraphqlWireResponseDescriptor._();

  static final List<ZorphyDescriptorField<GraphqlWireResponse, Object?>>
  _descriptorAllFields = [
    (ZorphyDescriptorField<GraphqlWireResponse, Object?>(
      'data',
      (entity) => entity.data,
      (entity, value) => entity.copyWith(data: value as Map<String, Object?>?),
    )),
    (ZorphyDescriptorField<GraphqlWireResponse, Object?>(
      'errors',
      (entity) => entity.errors,
      (entity, value) => entity.copyWith(errors: value as List<GraphqlError>),
    )),
    (ZorphyDescriptorField<GraphqlWireResponse, Object?>(
      'extensions',
      (entity) => entity.extensions,
      (entity, value) =>
          entity.copyWith(extensions: value as Map<String, Object?>),
    )),
  ];

  static final List<String> _descriptorPointers = [
    GraphqlWireResponse.dataPointer,
    GraphqlWireResponse.errorsPointer,
    GraphqlWireResponse.extensionsPointer,
  ];

  static final List<String> _descriptorWirePointers = [
    GraphqlWireResponse.dataPointer,
    GraphqlWireResponse.errorsPointer,
    GraphqlWireResponse.extensionsPointer,
  ];

  String get typeName {
    return 'GraphqlWireResponse';
  }

  List<ZorphyDescriptorField<GraphqlWireResponse, Object?>> get fields {
    return [
      ZorphyDescriptorField<GraphqlWireResponse, Object?>(
        'data',
        (entity) => entity.data,
        (entity, value) =>
            entity.copyWith(data: value as Map<String, Object?>?),
      ),
      ZorphyDescriptorField<GraphqlWireResponse, Object?>(
        'errors',
        (entity) => entity.errors,
        (entity, value) => entity.copyWith(errors: value as List<GraphqlError>),
      ),
      ZorphyDescriptorField<GraphqlWireResponse, Object?>(
        'extensions',
        (entity) => entity.extensions,
        (entity, value) =>
            entity.copyWith(extensions: value as Map<String, Object?>),
      ),
      ZorphyDescriptorField<GraphqlWireResponse, Object?>(
        'headers',
        (entity) => entity.headers,
        (entity, value) =>
            entity.copyWith(headers: value as Map<String, String>),
      ),
      ZorphyDescriptorField<GraphqlWireResponse, Object?>(
        'statusCode',
        (entity) => entity.statusCode,
        (entity, value) => entity.copyWith(statusCode: value as int?),
      ),
    ];
  }

  Map<String, Object?> toWire(GraphqlWireResponse entity) {
    return entity.toWire();
  }

  ZorphyBoundaryResult<GraphqlWireResponse> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
  }) {
    return GraphqlWireResponse.fromWire(raw, mode: mode);
  }

  ZorphyDescriptorField<GraphqlWireResponse, Object?>? fieldByPath(
    String jsonPointer,
  ) {
    return _descriptorByPointer(jsonPointer);
  }

  static ZorphyDescriptorField<GraphqlWireResponse, Object?>?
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
