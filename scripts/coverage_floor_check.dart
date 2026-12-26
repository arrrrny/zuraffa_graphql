// coverage_floor_check.dart - fail-closed ratchet check for line coverage.
//
// Reads a coverage lcov report and the committed coverage-floor.txt, computes
// the line coverage over hand-written lib/ code the same way the 100% gate
// (scripts/coverage_check.dart) does - generated *.g.dart / *.zorphy.dart /
// *.g.theme.dart and `coverage:ignore`-marked lines exempt - and exits
// non-zero when the report is missing, empty (total == 0), or falls below the
// committed floor. The floor is ratchet-only: this check never lowers it and
// never raises it automatically - a human moves the number up as coverage
// grows.
//
// Usage: dart run scripts/coverage_floor_check.dart <lcov.info> <coverage-floor.txt>
//
// Exit codes: 0 = at or above floor, 1 = missing/empty report or below floor,
// 2 = usage error.
import 'dart:io';

/// Whether [path] is generated output rather than hand-written source.
bool _isGenerated(String path) =>
    path.endsWith('.zorphy.dart') ||
    path.endsWith('.g.dart') ||
    path.endsWith('.g.theme.dart');

/// Lines of [path] exempted by the `package:coverage` markers
/// (`coverage:ignore-line`, `coverage:ignore-start`/`ignore-end` and
/// `coverage:ignore-file`), mirroring the rule `scripts/coverage_check.dart`
/// applies for the 100% gate, so the floor measures the same executable lines
/// the gate holds to. Returns an empty set when the file is not on disk.
Set<int> _ignoredLines(String path) {
  final file = File(path);
  if (!file.existsSync()) return const <int>{};
  final lines = file.readAsLinesSync();
  if (lines.any((line) => line.contains('coverage:ignore-file'))) {
    return {for (var number = 1; number <= lines.length; number++) number};
  }
  final ignored = <int>{};
  var inRange = false;
  for (var index = 0; index < lines.length; index++) {
    final line = lines[index];
    if (line.contains('coverage:ignore-start')) {
      inRange = true;
    }
    if (inRange || line.contains('coverage:ignore-line')) {
      ignored.add(index + 1);
    }
    if (line.contains('coverage:ignore-end')) {
      inRange = false;
    }
  }
  return ignored;
}

/// Reads the floor percentage from [floorPath]: the first line that is not a
/// comment and not blank.
double? _readFloor(String floorPath) {
  final file = File(floorPath);
  if (!file.existsSync()) return null;
  for (final raw in file.readAsLinesSync()) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    return double.tryParse(line);
  }
  return null;
}

/// Covered/total line counts from [lcovPath], with generated files and
/// coverage-ignore-marked lines excluded (the same executable-line set the
/// 100% gate measures), or null when the report does not exist. A report that
/// exists but contains no DA lines yields (0, 0).
({int hit, int total})? _computeCoverage(String lcovPath) {
  final report = File(lcovPath);
  if (!report.existsSync()) return null;
  final ignoredCache = <String, Set<int>>{};
  var hit = 0;
  var total = 0;
  String? current;
  for (final raw in report.readAsLinesSync()) {
    final line = raw.trim();
    if (line.startsWith('SF:')) {
      current = line.substring(3);
    } else if (line.startsWith('DA:') && current != null) {
      if (_isGenerated(current)) continue;
      final sourcePath = current; // non-null local for the closure below
      final ignored = ignoredCache.putIfAbsent(
        sourcePath,
        () => _ignoredLines(sourcePath),
      );
      final parts = line.substring(3).split(',');
      if (ignored.contains(int.parse(parts[0]))) continue;
      total++;
      if (int.parse(parts[1]) > 0) hit++;
    }
  }
  return (hit: hit, total: total);
}

/// Null when [lcovPath] meets or exceeds the floor in [floorPath]; otherwise
/// the reason the check must fail (missing report, no lines, or below floor).
String? checkCoverageFloor({
  required String lcovPath,
  required String floorPath,
}) {
  final floor = _readFloor(floorPath);
  if (floor == null) {
    return 'coverage_floor_check: no readable floor percentage in $floorPath';
  }
  final cov = _computeCoverage(lcovPath);
  if (cov == null) {
    return 'coverage_floor_check: missing coverage report $lcovPath';
  }
  if (cov.total == 0) {
    return 'coverage_floor_check: coverage report $lcovPath contains no lines';
  }
  final computed = double.parse((100 * cov.hit / cov.total).toStringAsFixed(2));
  if (computed < floor) {
    return 'coverage_floor_check: ${computed.toStringAsFixed(2)}% '
        '(${cov.hit}/${cov.total} lines) is below the floor '
        '${floor.toStringAsFixed(2)}%';
  }
  return null;
}

void main(List<String> arguments) {
  if (arguments.length != 2) {
    stderr.writeln(
      'usage: dart run scripts/coverage_floor_check.dart '
      '<lcov.info> <coverage-floor.txt>',
    );
    exit(2);
  }
  final reason = checkCoverageFloor(
    lcovPath: arguments[0],
    floorPath: arguments[1],
  );
  if (reason != null) {
    stderr.writeln(reason);
    exit(1);
  }
  stdout.writeln('coverage_floor_check: at or above floor');
}
