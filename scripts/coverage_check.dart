// coverage_check.dart - enforces 100% line coverage from an lcov report.
//
// Generated parts (`*.zorphy.dart`, `*.g.dart`) are exempt: they are
// regenerated output, never hand-edited behaviour, and the fleet's
// `zci coverage` exempts the same suffixes. A hand-written line can be
// exempted with the `package:coverage` markers (`coverage:ignore-line`,
// `coverage:ignore-start`/`ignore-end`, `coverage:ignore-file`) - used for
// members that are declared but unreachable by construction, e.g. an abstract
// spec's constructor. Every other hand-written lib/ line still has to be hit.
//
// Usage: dart run scripts/coverage_check.dart coverage/lcov.info
//
// Exit codes: 0 = every hand-written lib/ line was hit, 1 = uncovered lines
// remain, 2 = usage / missing report.
import 'dart:io';

/// Whether [path] is generated output rather than hand-written source.
bool _isGenerated(String path) =>
    path.endsWith('.zorphy.dart') || path.endsWith('.g.dart');

final Map<String, Set<int>> _ignoredLines = <String, Set<int>>{};

/// Lines of [path] exempted by the `package:coverage` markers:
/// `coverage:ignore-line`, `coverage:ignore-start`/`ignore-end` and
/// `coverage:ignore-file`.
Set<int> _ignored(String path) => _ignoredLines.putIfAbsent(path, () {
  final file = File(path);
  if (!file.existsSync()) return const <int>{};
  final lines = file.readAsLinesSync();
  if (lines.any((line) => line.contains('coverage:ignore-file'))) {
    return <int>{for (var number = 1; number <= lines.length; number++) number};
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
});

void main(List<String> arguments) {
  if (arguments.length != 1) {
    stderr.writeln('usage: dart run scripts/coverage_check.dart <lcov.info>');
    exit(2);
  }
  final report = File(arguments.single);
  if (!report.existsSync()) {
    stderr.writeln('coverage_check: no report at ${arguments.single}');
    exit(2);
  }

  var total = 0;
  var hit = 0;
  var missing = 0;
  var exempted = 0;
  String? currentFile;
  final uncovered = <String>[];
  for (final rawLine in report.readAsLinesSync()) {
    final line = rawLine.trim();
    if (line.startsWith('SF:')) {
      currentFile = line.substring(3);
    } else if (line.startsWith('DA:')) {
      if (currentFile != null && _isGenerated(currentFile)) {
        exempted++;
        continue;
      }
      final parts = line.substring(3).split(',');
      final number = int.parse(parts[0]);
      final hits = int.parse(parts[1]);
      if (currentFile != null && _ignored(currentFile).contains(number)) {
        exempted++;
        continue;
      }
      total++;
      if (hits > 0) {
        hit++;
      } else {
        missing++;
        uncovered.add('$currentFile:$number');
      }
    }
  }

  if (total == 0) {
    stderr.writeln('coverage_check: the report contains no lines');
    exit(2);
  }

  if (exempted > 0) {
    stdout.writeln('coverage_check: $exempted generated line(s) exempt');
  }
  final percent = 100 * hit / total;
  stdout.writeln(
    'coverage_check: ${percent.toStringAsFixed(2)}% '
    '($hit/$total lines)',
  );
  if (missing > 0) {
    stderr.writeln('coverage_check: $missing uncovered line(s):');
    for (final entry in uncovered) {
      stderr.writeln('  $entry');
    }
    exit(1);
  }
}
