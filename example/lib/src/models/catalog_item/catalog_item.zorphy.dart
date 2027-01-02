// dart format width=80
part of 'catalog_item.dart';

// ignore_for_file: type=lint
final class CatalogItem
    implements ZorphyEntityBase<String>, ZorphyBoundedWireEncodable {
  const CatalogItem.fromTrusted({
    required this.id,
    required this.name,
    required this.priceCents,
  });

  final String id;

  final String name;

  final int priceCents;

  static const CatalogItemLenses lenses = CatalogItemLenses();

  static const ZorphySingleKeyDescriptor<CatalogItem> descriptor =
      _CatalogItemDescriptor._();

  static const String idPointer = '/id';

  static const String namePointer = '/name';

  static const String priceCentsPointer = '/priceCents';

  CatalogItemCopyWith get copyWith => _CatalogItemCopyWith(this);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CatalogItem &&
        this.id == other.id &&
        this.name == other.name &&
        this.priceCents == other.priceCents;
  }

  @override
  int get hashCode => Object.hashAll([id, name, priceCents]);

  @override
  String toString() =>
      'CatalogItem(id: ${id}, name: ${name}, priceCents: ${priceCents})';

  String get principalKey => id;

  static ZorphyBoundaryResult<CatalogItem> fromWire(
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
      return BoundaryErr<CatalogItem>(
        targetType: 'CatalogItem',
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
        if (!<String>{'id', 'name', 'priceCents'}.contains(key)) {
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
    final Object? raw_id = rawMap['id'];
    final String? _id = _boundaryAs<String>(raw_id, idPointer, violations);
    final Object? raw_name = rawMap['name'];
    final String? _name = _boundaryAs<String>(
      raw_name,
      namePointer,
      violations,
    );
    final Object? raw_priceCents = rawMap['priceCents'];
    final int? _priceCents = _boundaryAs<int>(
      raw_priceCents,
      priceCentsPointer,
      violations,
    );
    if (violations.isNotEmpty) {
      return BoundaryErr<CatalogItem>(
        targetType: 'CatalogItem',
        violations: violations,
      );
    }
    return BoundaryOk<CatalogItem>(
      CatalogItem.fromTrusted(id: _id!, name: _name!, priceCents: _priceCents!),
    );
  }

  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) {
    if (depth > maxDepth) {
      throw StateError(
        'max_depth_exceeded: depth $depth > maxDepth $maxDepth while encoding CatalogItem',
      );
    }
    final map = <String, Object?>{};
    map['id'] = this.id;
    map['name'] = this.name;
    map['priceCents'] = this.priceCents;
    return map;
  }

  static ZorphyBoundaryResult<CatalogItem> fromJson(Map<String, dynamic> json) {
    return CatalogItem.fromWire(json);
  }

  Map<String, dynamic> toJson() {
    return toWire();
  }

  /// Resolves a JSON Pointer into a [ZorphyLens] over [CatalogItem].
  ///
  /// One switch step per segment, so a pointer costs O(depth)
  /// — no regex, no mirrors, no reflective lookup.
  ///
  /// A pointer this node does not carry answers `null`.
  static ZorphyLens<CatalogItem, Object?>? resolvePath(String pointer) {
    return switch (pointer) {
      idPointer => ZorphyLens<CatalogItem, Object?>(
        path: idPointer,
        get: (root) => root.id,
        set: (root, value) => root.copyWith(id: value as String),
      ),
      namePointer => ZorphyLens<CatalogItem, Object?>(
        path: namePointer,
        get: (root) => root.name,
        set: (root, value) => root.copyWith(name: value as String),
      ),
      priceCentsPointer => ZorphyLens<CatalogItem, Object?>(
        path: priceCentsPointer,
        get: (root) => root.priceCents,
        set: (root, value) => root.copyWith(priceCents: value as int),
      ),
      _ => null,
    };
  }
}

abstract interface class CatalogItemCopyWith {
  CatalogItem call({String? id, String? name, int? priceCents});
}

final class _CatalogItemCopyWith implements CatalogItemCopyWith {
  const _CatalogItemCopyWith(this._value);

  final CatalogItem _value;

  @override
  CatalogItem call({Object? id, Object? name, Object? priceCents}) {
    _value;
    return CatalogItem.fromTrusted(
      id: id == null ? _value.id : id as String,
      name: name == null ? _value.name : name as String,
      priceCents: priceCents == null ? _value.priceCents : priceCents as int,
    );
  }
}

final class CatalogItemPatch implements ZorphyPatch<CatalogItem> {
  CatalogItemPatch({
    PatchValue<String> id = const PatchValue.unchanged(),
    PatchValue<String> name = const PatchValue.unchanged(),
    PatchValue<int> priceCents = const PatchValue.unchanged(),
  }) : id = id,
       name = name,
       priceCents = priceCents;

  final PatchValue<String> id;

  final PatchValue<String> name;

  final PatchValue<int> priceCents;

  CatalogItemPatch withId(String value) {
    return CatalogItemPatch(
      id: PatchValue.set(value),
      name: this.name,
      priceCents: this.priceCents,
    );
  }

  CatalogItemPatch withName(String value) {
    return CatalogItemPatch(
      id: this.id,
      name: PatchValue.set(value),
      priceCents: this.priceCents,
    );
  }

  CatalogItemPatch withPriceCents(int value) {
    return CatalogItemPatch(
      id: this.id,
      name: this.name,
      priceCents: PatchValue.set(value),
    );
  }

  @override
  bool get isEmpty {
    return id.isUnchanged && name.isUnchanged && priceCents.isUnchanged;
  }

  @override
  bool get isNotEmpty {
    return !isEmpty;
  }

  @override
  Set<String> get changedPaths {
    final paths = <String>{};
    for (final pointer in this.id.changedPaths) {
      paths.add(
        pointer.isEmpty
            ? CatalogItem.idPointer
            : '${CatalogItem.idPointer}$pointer',
      );
    }
    for (final pointer in this.name.changedPaths) {
      paths.add(
        pointer.isEmpty
            ? CatalogItem.namePointer
            : '${CatalogItem.namePointer}$pointer',
      );
    }
    for (final pointer in this.priceCents.changedPaths) {
      paths.add(
        pointer.isEmpty
            ? CatalogItem.priceCentsPointer
            : '${CatalogItem.priceCentsPointer}$pointer',
      );
    }
    return paths;
  }

  @override
  CatalogItem apply(covariant CatalogItem target) {
    if (isEmpty) return target;
    return target.copyWith(
      id: this.id.isUnchanged ? target.id : this.id.valueOrNull,
      name: this.name.isUnchanged ? target.name : this.name.valueOrNull,
      priceCents: this.priceCents.isUnchanged
          ? target.priceCents
          : this.priceCents.valueOrNull,
    );
  }

  @override
  CatalogItemPatch compose(ZorphyPatch<CatalogItem> next) {
    if (next.isEmpty) return this;
    if (next is! CatalogItemPatch) {
      throw ArgumentError.value(
        next,
        'next',
        'CatalogItemPatch cannot compose ${next.runtimeType}',
      );
    }
    if (isEmpty) return next;
    return CatalogItemPatch(
      id: next.id.isUnchanged ? this.id : next.id,
      name: next.name.isUnchanged ? this.name : next.name,
      priceCents: next.priceCents.isUnchanged
          ? this.priceCents
          : next.priceCents,
    );
  }

  @override
  CatalogItemPatch invert(CatalogItem before) {
    return CatalogItemPatch(
      id: this.id.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.id),
      name: this.name.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.name),
      priceCents: this.priceCents.isUnchanged
          ? const PatchValue.unchanged()
          : PatchValue.set(before.priceCents),
    );
  }

  @override
  Map<String, Object?> toWire() {
    final wire = <String, Object?>{};
    if (this.id.isSet) wire['id'] = this.id.valueOrNull;
    if (this.name.isSet) wire['name'] = this.name.valueOrNull;
    if (this.priceCents.isSet) wire['priceCents'] = this.priceCents.valueOrNull;
    return wire;
  }

  Map<String, Object?> toEnvelope({Object? principalKey}) {
    return <String, Object?>{
      'entityType': 'CatalogItem',
      'patchKind': 'CatalogItem',
      'principalKey': principalKey,
      'ops': toWire(),
    };
  }

  static CatalogItemPatch diff(CatalogItem previous, CatalogItem next) {
    if (identical(previous, next)) return CatalogItemPatch();
    final patch_id = previous.id != next.id
        ? PatchValue<String>.set(next.id)
        : const PatchValue<String>.unchanged();
    final patch_name = previous.name != next.name
        ? PatchValue<String>.set(next.name)
        : const PatchValue<String>.unchanged();
    final patch_priceCents = previous.priceCents != next.priceCents
        ? PatchValue<int>.set(next.priceCents)
        : const PatchValue<int>.unchanged();
    return CatalogItemPatch(
      id: patch_id,
      name: patch_name,
      priceCents: patch_priceCents,
    );
  }

  static ZorphyBoundaryResult<CatalogItemPatch> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) {
    final violations = <FieldViolation>[];
    final ops = ZorphyPatchWire.opsOf(raw, '', violations);
    final prefix = ZorphyPatchWire.opsPathOf(raw);
    PatchValue<String>? idValue;
    if (ops != null && ops.containsKey('id')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['id'],
        '$prefix/id',
        violations,
      );
      idValue = (() {
        final idDecoded = ZorphyPatchWire.as<String>(
          rawValue,
          '$prefix/id',
          violations,
        );
        return idDecoded == null ? null : PatchValue<String>.set(idDecoded);
      })();
    }
    PatchValue<String>? nameValue;
    if (ops != null && ops.containsKey('name')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['name'],
        '$prefix/name',
        violations,
      );
      nameValue = (() {
        final nameDecoded = ZorphyPatchWire.as<String>(
          rawValue,
          '$prefix/name',
          violations,
        );
        return nameDecoded == null ? null : PatchValue<String>.set(nameDecoded);
      })();
    }
    PatchValue<int>? priceCentsValue;
    if (ops != null && ops.containsKey('priceCents')) {
      final Object? rawValue = ZorphyPatchWire.fieldValue(
        ops['priceCents'],
        '$prefix/priceCents',
        violations,
      );
      priceCentsValue = (() {
        final priceCentsDecoded = ZorphyPatchWire.as<int>(
          rawValue,
          '$prefix/priceCents',
          violations,
        );
        return priceCentsDecoded == null
            ? null
            : PatchValue<int>.set(priceCentsDecoded);
      })();
    }
    if (violations.isNotEmpty) {
      return BoundaryErr<CatalogItemPatch>(
        targetType: 'CatalogItemPatch',
        violations: violations,
      );
    }
    return BoundaryOk<CatalogItemPatch>(
      CatalogItemPatch(
        id: idValue ?? const PatchValue<String>.unchanged(),
        name: nameValue ?? const PatchValue<String>.unchanged(),
        priceCents: priceCentsValue ?? const PatchValue<int>.unchanged(),
      ),
    );
  }
}

class CatalogItemMockData {
  CatalogItemMockData._();

  static CatalogItem single({int seed = 0, int depth = 0}) {
    return CatalogItem.fromTrusted(
      id: 'id-${seed}',
      name: 'name-${seed}',
      priceCents: seed % 97 + 970,
    );
  }

  static CatalogItem? maybeSingle({int seed = 0, int depth = 0}) {
    try {
      return single(seed: seed, depth: depth);
    } on UnsupportedError {
      return null;
    }
  }

  static List<CatalogItem> list({int count = 10}) {
    return List<CatalogItem>.generate(count, (index) => single(seed: index));
  }

  static CatalogItemPatch samplePatch() {
    var patch = CatalogItemPatch();
    patch = patch.withId('id-${0}');
    patch = patch.withName('name-${0}');
    patch = patch.withPriceCents(0 % 97 + 970);
    return patch;
  }
}

class CatalogItemWireFixtures {
  CatalogItemWireFixtures._();

  static Map<String, Object?> validMap({int seed = 0}) {
    return CatalogItemMockData.single(seed: seed).toWire();
  }

  static List<Map<String, Object?>> corruptMaps() {
    final base = validMap();
    final maps = <Map<String, Object?>>[];
    maps.add(Map<String, Object?>.of(base)..remove('id'));
    maps.add(Map<String, Object?>.of(base)..['id'] = 12345);
    maps.add(Map<String, Object?>.of(base)..remove('name'));
    maps.add(Map<String, Object?>.of(base)..['name'] = 12345);
    maps.add(Map<String, Object?>.of(base)..remove('priceCents'));
    maps.add(Map<String, Object?>.of(base)..['priceCents'] = 'not-an-int');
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

/// Typed lenses over [CatalogItem] — one per writable field.
///
/// Compose with `then` to reach a nested value:
/// `CatalogItem.lenses.<field>.then(<Nested>.lenses.<leaf>)`.
final class CatalogItemLenses {
  const CatalogItemLenses();

  ZorphyLens<CatalogItem, String> get id =>
      const ZorphyLens<CatalogItem, String>(
        path: CatalogItem.idPointer,
        get: _getId,
        set: _setId,
      );

  static String _getId(CatalogItem root) => root.id;

  static CatalogItem _setId(CatalogItem root, String value) =>
      root.copyWith(id: value);

  ZorphyLens<CatalogItem, String> get name =>
      const ZorphyLens<CatalogItem, String>(
        path: CatalogItem.namePointer,
        get: _getName,
        set: _setName,
      );

  static String _getName(CatalogItem root) => root.name;

  static CatalogItem _setName(CatalogItem root, String value) =>
      root.copyWith(name: value);

  ZorphyLens<CatalogItem, int> get priceCents =>
      const ZorphyLens<CatalogItem, int>(
        path: CatalogItem.priceCentsPointer,
        get: _getPriceCents,
        set: _setPriceCents,
      );

  static int _getPriceCents(CatalogItem root) => root.priceCents;

  static CatalogItem _setPriceCents(CatalogItem root, int value) =>
      root.copyWith(priceCents: value);
}

/// Typed field descriptors over [CatalogItem] — one
/// `ZorphyField` per payload field, inherited fields
/// included (issue #247).
///
/// Query with the predicate methods, sort with `asc` /
/// `desc`, resolve wire pointers through
/// `CatalogItemFields.all`.
abstract final class CatalogItemFields {
  static const ZorphyField<CatalogItem, String> id =
      ZorphyField<CatalogItem, String>(
        name: 'id',
        jsonKey: 'id',
        pointer: CatalogItem.idPointer,
        get: _getId,
        set: _setId,
      );

  static const ZorphyField<CatalogItem, String> name =
      ZorphyField<CatalogItem, String>(
        name: 'name',
        jsonKey: 'name',
        pointer: CatalogItem.namePointer,
        get: _getName,
        set: _setName,
      );

  static const ZorphyField<CatalogItem, int> priceCents =
      ZorphyField<CatalogItem, int>(
        name: 'priceCents',
        jsonKey: 'priceCents',
        pointer: CatalogItem.priceCentsPointer,
        get: _getPriceCents,
        set: _setPriceCents,
      );

  static final List<ZorphyField<CatalogItem, Object?>> all = List.unmodifiable([
    id.asObject,
    name.asObject,
    priceCents.asObject,
  ]);

  static String _getId(CatalogItem root) => root.id;

  static CatalogItem _setId(CatalogItem root, String value) =>
      root.copyWith(id: value);

  static String _getName(CatalogItem root) => root.name;

  static CatalogItem _setName(CatalogItem root, String value) =>
      root.copyWith(name: value);

  static int _getPriceCents(CatalogItem root) => root.priceCents;

  static CatalogItem _setPriceCents(CatalogItem root, int value) =>
      root.copyWith(priceCents: value);
}

/// The reflection-free descriptor for [CatalogItem] (issue #251).
final class _CatalogItemDescriptor
    implements
        ZorphySingleKeyDescriptor<CatalogItem>,
        ZorphyPatchWireDecodable<CatalogItem>,
        ZorphyKeyMapDigestible<CatalogItem>,
        ZorphySingleKeyDigestible<CatalogItem> {
  const _CatalogItemDescriptor._();

  static final List<ZorphyDescriptorField<CatalogItem, Object?>>
  _descriptorAllFields = [
    (ZorphyDescriptorField<CatalogItem, Object?>(
      'id',
      (entity) => entity.id,
      (entity, value) => entity.copyWith(id: value as String),
    )),
    (ZorphyDescriptorField<CatalogItem, Object?>(
      'name',
      (entity) => entity.name,
      (entity, value) => entity.copyWith(name: value as String),
    )),
    (ZorphyDescriptorField<CatalogItem, Object?>(
      'priceCents',
      (entity) => entity.priceCents,
      (entity, value) => entity.copyWith(priceCents: value as int),
    )),
  ];

  static final List<String> _descriptorPointers = [
    CatalogItem.idPointer,
    CatalogItem.namePointer,
    CatalogItem.priceCentsPointer,
  ];

  static final List<String> _descriptorWirePointers = [
    CatalogItem.idPointer,
    CatalogItem.namePointer,
    CatalogItem.priceCentsPointer,
  ];

  String get typeName {
    return 'CatalogItem';
  }

  int get schemaVersion {
    return 1;
  }

  Map<String, Object?> Function(Map<String, Object?> raw, int fromVersion)?
  get migrateWire {
    return null;
  }

  List<ZorphyDescriptorField<CatalogItem, Object?>> get principalKeyFields {
    return [
      ZorphyDescriptorField<CatalogItem, Object?>(
        'id',
        (entity) => entity.id,
        (entity, value) => entity.copyWith(id: value as String),
      ),
    ];
  }

  ZorphyDescriptorField<CatalogItem, Object?> get principalKeyField {
    return principalKeyFields.single;
  }

  Map<String, Object?> encodeKey(CatalogItem entity) {
    return <String, Object?>{'id': entity.id};
  }

  ZorphyBoundaryResult<void> validateKey(CatalogItem entity) {
    final violations = <FieldViolation>[];
    if (violations.isEmpty) return const BoundaryOk<void>(null);
    return BoundaryErr<void>(
      targetType: 'CatalogItem',
      violations: List<FieldViolation>.unmodifiable(violations),
    );
  }

  String keyDigest(CatalogItem entity) {
    return _keySegment('id', entity.id);
  }

  static String _keySegment(String field, Object? value) {
    final text = value == null ? '' : value.toString();
    final tag = value == null ? '~' : '=';
    return '${field.length}:$field^@$tag${text.length}:$text|';
  }

  String keyDigestOf(Object key) {
    if (key is! String) {
      throw ArgumentError.value(key, 'id', 'expected String');
    }
    return _keySegment('id', key);
  }

  Object? keyComponent(CatalogItem entity, String field) {
    switch (field) {
      case 'id':
        return entity.id;
    }
    return null;
  }

  ZorphyBoundaryResult<String> decodeKey(Map<String, Object?> key) {
    final violations = <FieldViolation>[];
    final c0 = key['id'];
    if (c0 is! String) {
      violations.add(
        FieldViolation(
          path: CatalogItem.idPointer,
          expected: 'String',
          actual: c0 == null ? 'null' : c0.runtimeType.toString(),
          code: c0 == null ? 'missing_principal_key' : 'invalid_principal_key',
        ),
      );
    }
    if (violations.isNotEmpty) {
      return BoundaryErr(
        targetType: 'CatalogItem',
        violations: List<FieldViolation>.unmodifiable(violations),
      );
    }
    return BoundaryOk(c0 as String);
  }

  List<ZorphyDescriptorField<CatalogItem, Object?>> get fields {
    return [
      ZorphyDescriptorField<CatalogItem, Object?>(
        'id',
        (entity) => entity.id,
        (entity, value) => entity.copyWith(id: value as String),
      ),
      ZorphyDescriptorField<CatalogItem, Object?>(
        'name',
        (entity) => entity.name,
        (entity, value) => entity.copyWith(name: value as String),
      ),
      ZorphyDescriptorField<CatalogItem, Object?>(
        'priceCents',
        (entity) => entity.priceCents,
        (entity, value) => entity.copyWith(priceCents: value as int),
      ),
    ];
  }

  List<ZorphyIndex<CatalogItem>> get indexes {
    return const <ZorphyIndex<CatalogItem>>[];
  }

  ZorphyPatch<CatalogItem> diff(CatalogItem previous, CatalogItem next) {
    return CatalogItemPatch.diff(previous, next);
  }

  CatalogItem applyPatch(CatalogItem entity, ZorphyPatch<CatalogItem> patch) {
    return patch.apply(entity);
  }

  Map<String, Object?> toWire(CatalogItem entity) {
    return entity.toWire();
  }

  ZorphyBoundaryResult<CatalogItem> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
  }) {
    return CatalogItem.fromWire(raw, mode: mode);
  }

  ZorphyBoundaryResult<ZorphyPatch<CatalogItem>> patchFromWire(
    Map<String, Object?> raw,
  ) {
    return CatalogItemPatch.fromWire(raw)
        .fold<ZorphyBoundaryResult<ZorphyPatch<CatalogItem>>>(
          (value) => BoundaryOk<ZorphyPatch<CatalogItem>>(value),
          (error) => BoundaryErr<ZorphyPatch<CatalogItem>>(
            targetType: error.targetType,
            violations: error.violations,
          ),
        );
  }

  ZorphyBoundaryResult<String> keyDigestFromMap(Map<String, Object?> key) {
    final decoded = decodeKey(key);
    return decoded.fold<ZorphyBoundaryResult<String>>(
      (value) => BoundaryOk<String>(_keySegment('id', value)),
      (error) => BoundaryErr<String>(
        targetType: error.targetType,
        violations: error.violations,
      ),
    );
  }

  Object principalKeyOf(CatalogItem entity) {
    return entity.id;
  }

  ZorphyDescriptorField<CatalogItem, Object?>? fieldByPath(String jsonPointer) {
    return _descriptorByPointer(jsonPointer);
  }

  Set<String> conflictingPaths(
    ZorphyPatch<CatalogItem> a,
    ZorphyPatch<CatalogItem> b,
  ) {
    return a.conflictingPaths(b);
  }

  ZorphyPatch<CatalogItem> composePatches(
    ZorphyPatch<CatalogItem> base,
    ZorphyPatch<CatalogItem> next,
  ) {
    return base.compose(next);
  }

  static ZorphyDescriptorField<CatalogItem, Object?>? _descriptorByPointer(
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
