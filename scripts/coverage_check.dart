// coverage_check.dart - enforces 100% line coverage from an lcov report.
//
// Generated parts (`*.zorphy.dart`, `*.g.dart`) are exempt: they are
// regenerated output, never hand-edited behaviour, and the fleet's
// `zci coverage` exempts the same suffixes. Every hand-written lib/ line
// still has to be hit.
//
// Usage: dart run scripts/coverage_check.dart coverage/lcov.info
//
// Exit codes: 0 = every hand-written lib/ line was hit, 1 = uncovered lines
// remain, 2 = usage / missing report.
import 'dart:io';

/// Whether [path] is generated output rather than hand-written source.
bool _isGenerated(String path) =>
    path.endsWith('.zorphy.dart') || path.endsWith('.g.dart');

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
