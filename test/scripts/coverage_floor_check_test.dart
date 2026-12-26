// Tests for scripts/coverage_floor_check.dart - the fail-closed ratchet that
// CI runs against coverage/lcov.info.
import 'dart:io';

import 'package:test/test.dart';

import '../../scripts/coverage_floor_check.dart';

String _writeTemp(String suffix, String content) {
  final dir = Directory.systemTemp.createTempSync('coverage_floor_test_');
  final file = File('${dir.path}/$suffix')..writeAsStringSync(content);
  return file.path;
}

void main() {
  group('checkCoverageFloor', () {
    test('passes when coverage equals the floor', () {
      final lcov = _writeTemp('lcov.info', '''
SF:lib/src/a.dart
DA:1,10
DA:2,10
END_OF_RECORD
SF:lib/src/b.dart
DA:1,7
END_OF_RECORD
''');
      final floor = _writeTemp('floor.txt', '# ratchet floor\n100.00\n');
      expect(checkCoverageFloor(lcovPath: lcov, floorPath: floor), isNull);
    });

    test('fails when coverage is below the floor', () {
      final lcov = _writeTemp('lcov.info', '''
SF:lib/src/a.dart
DA:1,10
DA:2,0
END_OF_RECORD
''');
      final floor = _writeTemp('floor.txt', '100.00\n');
      final reason = checkCoverageFloor(lcovPath: lcov, floorPath: floor);
      expect(reason, isNotNull);
      expect(reason!, contains('below'));
    });

    test('fails when below-floor coverage would round up to the floor', () {
      // 99996/100000 = 99.996% rounds to 100.00 at 2 decimals but is genuinely
      // below the 100.00 floor: the check must compare unrounded, so this must
      // fail. The old rounded compare would have rounded up and passed.
      final lcov = _writeTemp(
        'lcov.info',
        [
          'SF:lib/src/a.dart',
          ...List.generate(99996, (index) => 'DA:${index + 1},1'),
          ...List.generate(4, (index) => 'DA:${99997 + index},0'),
          'END_OF_RECORD',
        ].join('\n'),
      );
      final floor = _writeTemp('floor.txt', '100.00\n');
      final reason = checkCoverageFloor(lcovPath: lcov, floorPath: floor);
      expect(reason, isNotNull);
      expect(reason!, contains('below'));
    });

    test('ignores generated files when computing coverage', () {
      final lcov = _writeTemp('lcov.info', '''
SF:lib/src/gen.g.dart
DA:1,0
DA:2,0
END_OF_RECORD
SF:lib/src/hand.dart
DA:1,5
DA:2,5
END_OF_RECORD
''');
      final floor = _writeTemp('floor.txt', '100.00\n');
      expect(checkCoverageFloor(lcovPath: lcov, floorPath: floor), isNull);
    });

    test('excludes coverage-ignore-marked unexecuted lines (matches the 100% gate)', () {
      // Lines: 1 hit, 2 ignore-start, 3 0-hit (marked), 4 ignore-end, 5 hit.
      // Without the marker exclusion the 0-hit line 3 would drag this to
      // 2/3 = 66.67% and fail; excluding it must give 2/2 = 100%.
      final source = _writeTemp('a.dart', '''
int executed() => 1;
// coverage:ignore-start an abstract spec is never instantiated
int neverExecuted() => 2;
// coverage:ignore-end
int alsoExecuted() => 3;
''');
      final lcov = _writeTemp(
        'lcov.info',
        'SF:$source\nDA:1,1\nDA:3,0\nDA:5,1\nEND_OF_RECORD\n',
      );
      final floor = _writeTemp('floor.txt', '100.00\n');
      expect(checkCoverageFloor(lcovPath: lcov, floorPath: floor), isNull);
    });

    test('still fails on a non-marked 0-hit line', () {
      // No coverage:ignore markers: the 0-hit line counts, so 1/2 < 100.
      final source = _writeTemp('b.dart', '''
int executed() => 1;
int neverHit() => 2;
''');
      final lcov = _writeTemp(
        'lcov.info',
        'SF:$source\nDA:1,1\nDA:2,0\nEND_OF_RECORD\n',
      );
      final floor = _writeTemp('floor.txt', '100.00\n');
      final reason = checkCoverageFloor(lcovPath: lcov, floorPath: floor);
      expect(reason, isNotNull);
      expect(reason!, contains('below'));
    });

    test('fails when the lcov report is missing', () {
      final floor = _writeTemp('floor.txt', '100.00\n');
      final reason = checkCoverageFloor(
        lcovPath: '/nonexistent/lcov.info',
        floorPath: floor,
      );
      expect(reason, isNotNull);
      expect(reason!, contains('missing'));
    });

    test('fails when the report has no lines', () {
      final lcov = _writeTemp(
        'lcov.info',
        'TN:\nSF:lib/src/a.dart\nEND_OF_RECORD\n',
      );
      final floor = _writeTemp('floor.txt', '100.00\n');
      final reason = checkCoverageFloor(lcovPath: lcov, floorPath: floor);
      expect(reason, isNotNull);
      expect(reason!, contains('no lines'));
    });

    test('fails when the floor file has no readable number', () {
      final lcov = _writeTemp(
        'lcov.info',
        'SF:lib/src/a.dart\nDA:1,1\nEND_OF_RECORD\n',
      );
      final floor = _writeTemp('floor.txt', '# only comments\n');
      final reason = checkCoverageFloor(lcovPath: lcov, floorPath: floor);
      expect(reason, isNotNull);
      expect(reason!, contains('floor'));
    });
  });
}
