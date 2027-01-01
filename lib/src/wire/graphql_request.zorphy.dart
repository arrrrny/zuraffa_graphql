// dart format width=80
part of 'graphql_request.dart';

// ignore_for_file: type=lint
final class _ZorphyCopyWithSentinel {
  const _ZorphyCopyWithSentinel();
}

const Object _sentinel = _ZorphyCopyWithSentinel();
bool _zorphyCopyWithIdentical(Object? a, Object? b) {
  return identical(a, b);
}

final class GraphqlRequest
    implements ZorphyValueBase, ZorphyBoundedWireEncodable {
  /// Mirrors the spec constructor, so a caller can build this value
  /// where a constant is required — an annotation, a `const` default.
  ///
  /// The parameters are FIELD FORMALS: no collection field is copied, so
  /// a mutable collection handed here becomes this value's contents.
  /// Pass an immutable collection, or use [fromTrusted], which snapshots
  /// every collection it is handed.
  const GraphqlRequest({
    required this.document,
    this.operationName,
    this.kind = GraphqlOperationKind.query,
    this.variables = const <String, Object?>{},
    this.headers = const <String, String>{},
    this.extensions = const <String, Object?>{},
    this.uploads = const <GraphqlUpload>[],
    this.idempotent = true,
  });

  GraphqlRequest.fromTrusted({
    required this.document,
    this.operationName,
    this.kind = GraphqlOperationKind.query,
    Map<String, Object?> variables = const <String, Object?>{},
    Map<String, String> headers = const <String, String>{},
    Map<String, Object?> extensions = const <String, Object?>{},
    List<GraphqlUpload> uploads = const <GraphqlUpload>[],
    this.idempotent = true,
  }) : variables = Map<String, Object?>.unmodifiable(variables),
       headers = Map<String, String>.unmodifiable(headers),
       extensions = Map<String, Object?>.unmodifiable(extensions),
       uploads = List<GraphqlUpload>.unmodifiable(uploads);

  final String document;

  final String? operationName;

  final GraphqlOperationKind kind;

  final Map<String, Object?> variables;

  final Map<String, String> headers;

  final Map<String, Object?> extensions;

  final List<GraphqlUpload> uploads;

  final bool idempotent;

  static const GraphqlRequestLenses lenses = GraphqlRequestLenses();

  static const ZorphyValueDescriptor<GraphqlRequest> descriptor =
      _GraphqlRequestDescriptor._();

  static const String documentPointer = '/query';

  static const String operationNamePointer = '/operationName';

  static const String kindPointer = '/kind';

  static const String variablesPointer = '/variables';

  static const String headersPointer = '/headers';

  static const String extensionsPointer = '/extensions';

  static const String uploadsPointer = '/uploads';

  static const String idempotentPointer = '/idempotent';

  GraphqlRequestCopyWith get copyWith => _GraphqlRequestCopyWith(this);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GraphqlRequest &&
        this.document == other.document &&
        this.operationName == other.operationName &&
        this.kind == other.kind &&
        ZorphyCollections.equals(this.variables, other.variables) &&
        ZorphyCollections.equals(this.headers, other.headers) &&
        ZorphyCollections.equals(this.extensions, other.extensions) &&
        ZorphyCollections.equals(this.uploads, other.uploads) &&
        this.idempotent == other.idempotent;
  }

  @override
  int get hashCode => Object.hashAll([
    document,
    operationName,
    kind,
    ZorphyCollections.hash(variables),
    ZorphyCollections.hash(headers),
    ZorphyCollections.hash(extensions),
    ZorphyCollections.hash(uploads),
    idempotent,
  ]);

  @override
  String toString() =>
      'GraphqlRequest(document: ${document}, operationName: ${operationName}, kind: ${kind}, variables: ${variables}, headers: ${headers}, extensions: ${extensions}, uploads: ${uploads}, idempotent: ${idempotent})';

  static ZorphyBoundaryResult<GraphqlRequest> fromWire(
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
      return BoundaryErr<GraphqlRequest>(
        targetType: 'GraphqlRequest',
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
          'query',
          'operationName',
          'variables',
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
    final Object? raw_document = rawMap['query'];
    final String? _document = _boundaryAs<String>(
      raw_document,
      documentPointer,
      violations,
    );
    final Object? raw_operationName = rawMap['operationName'];
    String? _operationName;
    if (raw_operationName != null) {
      _operationName = _boundaryAs<String>(
        raw_operationName,
        operationNamePointer,
        violations,
      );
    }
    final Object? raw_variables = rawMap['variables'];
    Map<String, Object?>? _variables;
    if (rawMap.containsKey('variables')) {
      final map_variables = _boundaryObject(
        raw_variables,
        variablesPointer,
        violations,
      );
      if (map_variables != null) {
        final decoded_variables = <String, Object?>{};
        for (final entry in map_variables.entries) {
          final path_variables =
              variablesPointer + '/' + ZorphyPatchWire.pointerToken(entry.key);
          if (map_variables[entry.key] == null) {
            decoded_variables[entry.key] = null;
          } else {
            final element_variables = _boundaryAs<Object?>(
              map_variables[entry.key],
              path_variables,
              violations,
            );
            if (element_variables != null) {
              decoded_variables[entry.key] = element_variables;
            }
          }
        }
        _variables = decoded_variables;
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
      return BoundaryErr<GraphqlRequest>(
        targetType: 'GraphqlRequest',
        violations: violations,
      );
    }
    return BoundaryOk<GraphqlRequest>(
      GraphqlRequest.fromTrusted(
        document: _document!,
        operationName: _operationName,
        kind: _zorphyDefault_kind(),
        variables: rawMap.containsKey('variables')
            ? _variables!
            : _zorphyDefault_variables(),
        headers: _zorphyDefault_headers(),
        extensions: rawMap.containsKey('extensions')
            ? _extensions!
            : _zorphyDefault_extensions(),
        uploads: _zorphyDefault_uploads(),
        idempotent: _zorphyDefault_idempotent(),
      ),
    );
  }

  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) {
    if (depth > maxDepth) {
      throw StateError(
        'max_depth_exceeded: depth $depth > maxDepth $maxDepth while encoding GraphqlRequest',
      );
    }
    final map = <String, Object?>{};
    map['query'] = this.document;
    final _operationName = this.operationName;
    if (_operationName != null) {
      map['operationName'] = _operationName;
    }
    map['variables'] = this.variables;
    map['extensions'] = this.extensions;
    return map;
  }

  static GraphqlOperationKind _zorphyDefault_kind() {
    return GraphqlOperationKind.query;
  }

  static Map<String, Object?> _zorphyDefault_variables() {
    return const <String, Object?>{};
  }

  static Map<String, String> _zorphyDefault_headers() {
    return const <String, String>{};
  }

  static Map<String, Object?> _zorphyDefault_extensions() {
    return const <String, Object?>{};
  }

  static List<GraphqlUpload> _zorphyDefault_uploads() {
    return const <GraphqlUpload>[];
  }

  static bool _zorphyDefault_idempotent() {
    return true;
  }

  static ZorphyBoundaryResult<GraphqlRequest> fromJson(
    Map<String, dynamic> json,
  ) {
    return GraphqlRequest.fromWire(json);
  }

  Map<String, dynamic> toJson() {
    return toWire();
  }

  /// Resolves a JSON Pointer into a [ZorphyLens] over [GraphqlRequest].
  ///
  /// One switch step per segment, so a pointer costs O(depth)
  /// — no regex, no mirrors, no reflective lookup.
  ///
  /// A pointer this node does not carry answers `null`.
  static ZorphyLens<GraphqlRequest, Object?>? resolvePath(String pointer) {
    return switch (pointer) {
      documentPointer => ZorphyLens<GraphqlRequest, Object?>(
        path: documentPointer,
        get: (root) => root.document,
        set: (root, value) => root.copyWith(document: value as String),
      ),
      operationNamePointer => ZorphyLens<GraphqlRequest, Object?>(
        path: operationNamePointer,
        get: (root) => root.operationName,
        set: (root, value) => root.copyWith(operationName: value as String?),
      ),
      kindPointer => ZorphyLens<GraphqlRequest, Object?>(
        path: kindPointer,
        get: (root) => root.kind,
        set: (root, value) =>
            root.copyWith(kind: value as GraphqlOperationKind),
      ),
      variablesPointer => ZorphyLens<GraphqlRequest, Object?>(
        path: variablesPointer,
        get: (root) => root.variables,
        set: (root, value) =>
            root.copyWith(variables: value as Map<String, Object?>),
      ),
      headersPointer => ZorphyLens<GraphqlRequest, Object?>(
        path: headersPointer,
        get: (root) => root.headers,
        set: (root, value) =>
            root.copyWith(headers: value as Map<String, String>),
      ),
      extensionsPointer => ZorphyLens<GraphqlRequest, Object?>(
        path: extensionsPointer,
        get: (root) => root.extensions,
        set: (root, value) =>
            root.copyWith(extensions: value as Map<String, Object?>),
      ),
      uploadsPointer => ZorphyLens<GraphqlRequest, Object?>(
        path: uploadsPointer,
        get: (root) => root.uploads,
        set: (root, value) =>
            root.copyWith(uploads: value as List<GraphqlUpload>),
      ),
      idempotentPointer => ZorphyLens<GraphqlRequest, Object?>(
        path: idempotentPointer,
        get: (root) => root.idempotent,
        set: (root, value) => root.copyWith(idempotent: value as bool),
      ),
      _ => null,
    };
  }
}

abstract interface class GraphqlRequestCopyWith {
  GraphqlRequest call({
    String? document,
    Object? operationName = _sentinel,
    GraphqlOperationKind? kind,
    Map<String, Object?>? variables,
    Map<String, String>? headers,
    Map<String, Object?>? extensions,
    List<GraphqlUpload>? uploads,
    bool? idempotent,
  });
}

final class _GraphqlRequestCopyWith implements GraphqlRequestCopyWith {
  const _GraphqlRequestCopyWith(this._value);

  final GraphqlRequest _value;

  @override
  GraphqlRequest call({
    Object? document,
    Object? operationName = _sentinel,
    Object? kind,
    Object? variables,
    Object? headers,
    Object? extensions,
    Object? uploads,
    Object? idempotent,
  }) {
    _value;
    return GraphqlRequest.fromTrusted(
      document: document == null ? _value.document : document as String,
      operationName: _zorphyCopyWithIdentical(operationName, _sentinel)
          ? _value.operationName
          : operationName as String?,
      kind: kind == null ? _value.kind : kind as GraphqlOperationKind,
      variables: variables == null
          ? _value.variables
          : variables as Map<String, Object?>,
      headers: headers == null
          ? _value.headers
          : headers as Map<String, String>,
      extensions: extensions == null
          ? _value.extensions
          : extensions as Map<String, Object?>,
      uploads: uploads == null
          ? _value.uploads
          : uploads as List<GraphqlUpload>,
      idempotent: idempotent == null ? _value.idempotent : idempotent as bool,
    );
  }
}

class GraphqlRequestMockData {
  GraphqlRequestMockData._();

  static GraphqlRequest single({int seed = 0, int depth = 0}) {
    if (depth > 8) {
      throw UnsupportedError(
        'GraphqlRequestMockData cannot seed a cyclic contract graph: the nested chain is deeper than 8 levels',
      );
    }
    return GraphqlRequest.fromTrusted(
      document: 'document-${seed}',
      operationName: 'operationname-${seed}',
      kind: GraphqlOperationKind
          .values[seed % GraphqlOperationKind.values.length],
      variables: {},
      headers: {'headers-${seed}': 'headers-${seed}'},
      extensions: {},
      uploads: [
        ?GraphqlUploadMockData.maybeSingle(seed: seed, depth: depth + 1),
      ],
      idempotent: (seed + 81) % 2 == 0,
    );
  }

  static GraphqlRequest? maybeSingle({int seed = 0, int depth = 0}) {
    try {
      return single(seed: seed, depth: depth);
    } on UnsupportedError {
      return null;
    }
  }

  static List<GraphqlRequest> list({int count = 10}) {
    return List<GraphqlRequest>.generate(count, (index) => single(seed: index));
  }
}

class GraphqlRequestWireFixtures {
  GraphqlRequestWireFixtures._();

  static Map<String, Object?> validMap({int seed = 0}) {
    return GraphqlRequestMockData.single(seed: seed).toWire();
  }

  static List<Map<String, Object?>> corruptMaps() {
    final base = validMap();
    final maps = <Map<String, Object?>>[];
    maps.add(Map<String, Object?>.of(base)..remove('query'));
    maps.add(Map<String, Object?>.of(base)..['query'] = 12345);
    maps.add(Map<String, Object?>.of(base)..['operationName'] = 12345);
    maps.add(Map<String, Object?>.of(base)..['variables'] = 'not-a-map');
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

/// Typed lenses over [GraphqlRequest] — one per writable field.
///
/// Compose with `then` to reach a nested value:
/// `GraphqlRequest.lenses.<field>.then(<Nested>.lenses.<leaf>)`.
final class GraphqlRequestLenses {
  const GraphqlRequestLenses();

  ZorphyLens<GraphqlRequest, String> get document =>
      const ZorphyLens<GraphqlRequest, String>(
        path: GraphqlRequest.documentPointer,
        get: _getDocument,
        set: _setDocument,
      );

  static String _getDocument(GraphqlRequest root) => root.document;

  static GraphqlRequest _setDocument(GraphqlRequest root, String value) =>
      root.copyWith(document: value);

  ZorphyLens<GraphqlRequest, String?> get operationName =>
      const ZorphyLens<GraphqlRequest, String?>(
        path: GraphqlRequest.operationNamePointer,
        get: _getOperationName,
        set: _setOperationName,
      );

  static String? _getOperationName(GraphqlRequest root) => root.operationName;

  static GraphqlRequest _setOperationName(GraphqlRequest root, String? value) =>
      root.copyWith(operationName: value);

  ZorphyLens<GraphqlRequest, GraphqlOperationKind> get kind =>
      const ZorphyLens<GraphqlRequest, GraphqlOperationKind>(
        path: GraphqlRequest.kindPointer,
        get: _getKind,
        set: _setKind,
      );

  static GraphqlOperationKind _getKind(GraphqlRequest root) => root.kind;

  static GraphqlRequest _setKind(
    GraphqlRequest root,
    GraphqlOperationKind value,
  ) => root.copyWith(kind: value);

  ZorphyLens<GraphqlRequest, Map<String, Object?>> get variables =>
      const ZorphyLens<GraphqlRequest, Map<String, Object?>>(
        path: GraphqlRequest.variablesPointer,
        get: _getVariables,
        set: _setVariables,
      );

  static Map<String, Object?> _getVariables(GraphqlRequest root) =>
      root.variables;

  static GraphqlRequest _setVariables(
    GraphqlRequest root,
    Map<String, Object?> value,
  ) => root.copyWith(variables: value);

  ZorphyLens<GraphqlRequest, Map<String, String>> get headers =>
      const ZorphyLens<GraphqlRequest, Map<String, String>>(
        path: GraphqlRequest.headersPointer,
        get: _getHeaders,
        set: _setHeaders,
      );

  static Map<String, String> _getHeaders(GraphqlRequest root) => root.headers;

  static GraphqlRequest _setHeaders(
    GraphqlRequest root,
    Map<String, String> value,
  ) => root.copyWith(headers: value);

  ZorphyLens<GraphqlRequest, Map<String, Object?>> get extensions =>
      const ZorphyLens<GraphqlRequest, Map<String, Object?>>(
        path: GraphqlRequest.extensionsPointer,
        get: _getExtensions,
        set: _setExtensions,
      );

  static Map<String, Object?> _getExtensions(GraphqlRequest root) =>
      root.extensions;

  static GraphqlRequest _setExtensions(
    GraphqlRequest root,
    Map<String, Object?> value,
  ) => root.copyWith(extensions: value);

  ZorphyLens<GraphqlRequest, List<GraphqlUpload>> get uploads =>
      const ZorphyLens<GraphqlRequest, List<GraphqlUpload>>(
        path: GraphqlRequest.uploadsPointer,
        get: _getUploads,
        set: _setUploads,
      );

  static List<GraphqlUpload> _getUploads(GraphqlRequest root) => root.uploads;

  static GraphqlRequest _setUploads(
    GraphqlRequest root,
    List<GraphqlUpload> value,
  ) => root.copyWith(uploads: value);

  ZorphyLens<GraphqlRequest, bool> get idempotent =>
      const ZorphyLens<GraphqlRequest, bool>(
        path: GraphqlRequest.idempotentPointer,
        get: _getIdempotent,
        set: _setIdempotent,
      );

  static bool _getIdempotent(GraphqlRequest root) => root.idempotent;

  static GraphqlRequest _setIdempotent(GraphqlRequest root, bool value) =>
      root.copyWith(idempotent: value);
}

/// Typed field descriptors over [GraphqlRequest] — one
/// `ZorphyField` per payload field, inherited fields
/// included (issue #247).
///
/// Query with the predicate methods, sort with `asc` /
/// `desc`, resolve wire pointers through
/// `GraphqlRequestFields.all`.
abstract final class GraphqlRequestFields {
  static const ZorphyField<GraphqlRequest, String> document =
      ZorphyField<GraphqlRequest, String>(
        name: 'document',
        jsonKey: 'query',
        pointer: GraphqlRequest.documentPointer,
        wireName: 'query',
        get: _getDocument,
        set: _setDocument,
      );

  static const ZorphyField<GraphqlRequest, String?> operationName =
      ZorphyField<GraphqlRequest, String?>(
        name: 'operationName',
        jsonKey: 'operationName',
        pointer: GraphqlRequest.operationNamePointer,
        get: _getOperationName,
        set: _setOperationName,
      );

  static const ZorphyField<GraphqlRequest, GraphqlOperationKind> kind =
      ZorphyField<GraphqlRequest, GraphqlOperationKind>(
        name: 'kind',
        jsonKey: 'kind',
        pointer: GraphqlRequest.kindPointer,
        ignore: true,
        get: _getKind,
        set: _setKind,
      );

  static const ZorphyField<GraphqlRequest, Map<String, Object?>> variables =
      ZorphyField<GraphqlRequest, Map<String, Object?>>(
        name: 'variables',
        jsonKey: 'variables',
        pointer: GraphqlRequest.variablesPointer,
        get: _getVariables,
        set: _setVariables,
      );

  static const ZorphyField<GraphqlRequest, Map<String, String>> headers =
      ZorphyField<GraphqlRequest, Map<String, String>>(
        name: 'headers',
        jsonKey: 'headers',
        pointer: GraphqlRequest.headersPointer,
        ignore: true,
        get: _getHeaders,
        set: _setHeaders,
      );

  static const ZorphyField<GraphqlRequest, Map<String, Object?>> extensions =
      ZorphyField<GraphqlRequest, Map<String, Object?>>(
        name: 'extensions',
        jsonKey: 'extensions',
        pointer: GraphqlRequest.extensionsPointer,
        get: _getExtensions,
        set: _setExtensions,
      );

  static const ZorphyField<GraphqlRequest, List<GraphqlUpload>> uploads =
      ZorphyField<GraphqlRequest, List<GraphqlUpload>>(
        name: 'uploads',
        jsonKey: 'uploads',
        pointer: GraphqlRequest.uploadsPointer,
        ignore: true,
        get: _getUploads,
        set: _setUploads,
      );

  static const ZorphyField<GraphqlRequest, bool> idempotent =
      ZorphyField<GraphqlRequest, bool>(
        name: 'idempotent',
        jsonKey: 'idempotent',
        pointer: GraphqlRequest.idempotentPointer,
        ignore: true,
        get: _getIdempotent,
        set: _setIdempotent,
      );

  static final List<ZorphyField<GraphqlRequest, Object?>> all =
      List.unmodifiable([
        document.asObject,
        operationName.asObject,
        kind.asObject,
        variables.asObject,
        headers.asObject,
        extensions.asObject,
        uploads.asObject,
        idempotent.asObject,
      ]);

  static String _getDocument(GraphqlRequest root) => root.document;

  static GraphqlRequest _setDocument(GraphqlRequest root, String value) =>
      root.copyWith(document: value);

  static String? _getOperationName(GraphqlRequest root) => root.operationName;

  static GraphqlRequest _setOperationName(GraphqlRequest root, String? value) =>
      root.copyWith(operationName: value);

  static GraphqlOperationKind _getKind(GraphqlRequest root) => root.kind;

  static GraphqlRequest _setKind(
    GraphqlRequest root,
    GraphqlOperationKind value,
  ) => root.copyWith(kind: value);

  static Map<String, Object?> _getVariables(GraphqlRequest root) =>
      root.variables;

  static GraphqlRequest _setVariables(
    GraphqlRequest root,
    Map<String, Object?> value,
  ) => root.copyWith(variables: value);

  static Map<String, String> _getHeaders(GraphqlRequest root) => root.headers;

  static GraphqlRequest _setHeaders(
    GraphqlRequest root,
    Map<String, String> value,
  ) => root.copyWith(headers: value);

  static Map<String, Object?> _getExtensions(GraphqlRequest root) =>
      root.extensions;

  static GraphqlRequest _setExtensions(
    GraphqlRequest root,
    Map<String, Object?> value,
  ) => root.copyWith(extensions: value);

  static List<GraphqlUpload> _getUploads(GraphqlRequest root) => root.uploads;

  static GraphqlRequest _setUploads(
    GraphqlRequest root,
    List<GraphqlUpload> value,
  ) => root.copyWith(uploads: value);

  static bool _getIdempotent(GraphqlRequest root) => root.idempotent;

  static GraphqlRequest _setIdempotent(GraphqlRequest root, bool value) =>
      root.copyWith(idempotent: value);
}

/// The reflection-free value descriptor for [GraphqlRequest] (arrrrny/zorphy#1167).
final class _GraphqlRequestDescriptor
    implements ZorphyValueDescriptor<GraphqlRequest> {
  const _GraphqlRequestDescriptor._();

  static final List<ZorphyDescriptorField<GraphqlRequest, Object?>>
  _descriptorAllFields = [
    (ZorphyDescriptorField<GraphqlRequest, Object?>(
      'document',
      (entity) => entity.document,
      (entity, value) => entity.copyWith(document: value as String),
    )),
    (ZorphyDescriptorField<GraphqlRequest, Object?>(
      'operationName',
      (entity) => entity.operationName,
      (entity, value) => entity.copyWith(operationName: value as String?),
    )),
    (ZorphyDescriptorField<GraphqlRequest, Object?>(
      'variables',
      (entity) => entity.variables,
      (entity, value) =>
          entity.copyWith(variables: value as Map<String, Object?>),
    )),
    (ZorphyDescriptorField<GraphqlRequest, Object?>(
      'extensions',
      (entity) => entity.extensions,
      (entity, value) =>
          entity.copyWith(extensions: value as Map<String, Object?>),
    )),
  ];

  static final List<String> _descriptorPointers = [
    GraphqlRequest.documentPointer,
    GraphqlRequest.operationNamePointer,
    GraphqlRequest.variablesPointer,
    GraphqlRequest.extensionsPointer,
  ];

  static final List<String> _descriptorWirePointers = [
    '/query',
    GraphqlRequest.operationNamePointer,
    GraphqlRequest.variablesPointer,
    GraphqlRequest.extensionsPointer,
  ];

  String get typeName {
    return 'GraphqlRequest';
  }

  List<ZorphyDescriptorField<GraphqlRequest, Object?>> get fields {
    return [
      ZorphyDescriptorField<GraphqlRequest, Object?>(
        'document',
        (entity) => entity.document,
        (entity, value) => entity.copyWith(document: value as String),
      ),
      ZorphyDescriptorField<GraphqlRequest, Object?>(
        'operationName',
        (entity) => entity.operationName,
        (entity, value) => entity.copyWith(operationName: value as String?),
      ),
      ZorphyDescriptorField<GraphqlRequest, Object?>(
        'kind',
        (entity) => entity.kind,
        (entity, value) => entity.copyWith(kind: value as GraphqlOperationKind),
      ),
      ZorphyDescriptorField<GraphqlRequest, Object?>(
        'variables',
        (entity) => entity.variables,
        (entity, value) =>
            entity.copyWith(variables: value as Map<String, Object?>),
      ),
      ZorphyDescriptorField<GraphqlRequest, Object?>(
        'headers',
        (entity) => entity.headers,
        (entity, value) =>
            entity.copyWith(headers: value as Map<String, String>),
      ),
      ZorphyDescriptorField<GraphqlRequest, Object?>(
        'extensions',
        (entity) => entity.extensions,
        (entity, value) =>
            entity.copyWith(extensions: value as Map<String, Object?>),
      ),
      ZorphyDescriptorField<GraphqlRequest, Object?>(
        'uploads',
        (entity) => entity.uploads,
        (entity, value) =>
            entity.copyWith(uploads: value as List<GraphqlUpload>),
      ),
      ZorphyDescriptorField<GraphqlRequest, Object?>(
        'idempotent',
        (entity) => entity.idempotent,
        (entity, value) => entity.copyWith(idempotent: value as bool),
      ),
    ];
  }

  Map<String, Object?> toWire(GraphqlRequest entity) {
    return entity.toWire();
  }

  ZorphyBoundaryResult<GraphqlRequest> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
  }) {
    return GraphqlRequest.fromWire(raw, mode: mode);
  }

  ZorphyDescriptorField<GraphqlRequest, Object?>? fieldByPath(
    String jsonPointer,
  ) {
    return _descriptorByPointer(jsonPointer);
  }

  static ZorphyDescriptorField<GraphqlRequest, Object?>? _descriptorByPointer(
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
