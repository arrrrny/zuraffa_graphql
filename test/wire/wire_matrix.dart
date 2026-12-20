import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

/// One archetype's row in the wire matrix.
///
/// Every row runs the same four paths - codec, strict-mode rejection,
/// copyWith and mock seeding - so a field kind (scalar, nullable, list, map,
/// nested archetype, ignored transport metadata) is pinned the same way
/// whichever archetype declares it.
void wireMatrix<T extends Object>({
  required String name,
  required T baseline,
  required Map<String, Object?> Function(T value) encode,
  required ZorphyBoundaryResult<T> Function(
    Map<String, Object?> raw, {
    ZorphyWireMode mode,
  })
  decode,
  required T Function(T value) mutate,
  required T Function() mock,
  bool valueRoundTrip = true,
}) {
  group('$name wire matrix', () {
    test('codec: fromWire(toWire(value)) keeps the wire surface', () {
      final decoded = decode(encode(baseline)).getOrThrow();
      expect(encode(decoded), equals(encode(baseline)));
      if (valueRoundTrip) expect(decoded, equals(baseline));
    });

    test('codec: strict mode rejects an unknown field', () {
      final raw = <String, Object?>{...encode(baseline), 'unknownField': 1};
      final result = decode(raw, mode: ZorphyWireMode.strict);
      expect(result, isA<BoundaryErr<T>>());
      final violations = (result as BoundaryErr<T>).violations;
      expect(
        violations.any(
          (violation) =>
              violation.path == '/unknownField' &&
              violation.code == 'unknown_field',
        ),
        isTrue,
      );
    });

    test('copyWith isolates the changed field', () {
      final changed = mutate(baseline);
      expect(changed, isNot(equals(baseline)));
    });

    test('mock: a seeded fixture decodes from its own wire form', () {
      final seeded = mock();
      final decoded = decode(encode(seeded));
      expect(decoded.isOk, isTrue);
      expect(encode(decoded.getOrThrow()), equals(encode(seeded)));
    });
  });
}
