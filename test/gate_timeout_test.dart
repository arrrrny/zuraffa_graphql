// gate_timeout_test.dart - pins the repo's declared gate budget.
//
// The merge pipeline sizes a gate from the repo's own declaration:
// `# gate-timeout: <seconds>` in scripts/local_ci.sh (precedence --budget >
// $GATE_TIMEOUT > the header > the 5400 s fallback; forklift
// docs/forklift-scripts.md, scripts/gate-run.sh). Issue #33 is what an
// undeclared budget costs: the changed-slice mutation sweep was killed at
// 1800 s after sweeping 149 of 207 mutants (~12 s/mutant at
// --concurrency=2) with every swept mutant killed - the changed slice alone
// is ~42 minutes, and a full shard is heavier.
//
// The declaration is pinned here rather than explained beside the header: a
// local_ci.sh rollout re-inserts only the `# gate-timeout:` line after the
// shebang, so an explanatory comment next to it is overwritten.
import 'dart:io';

import 'package:test/test.dart';

/// The budget the changed-slice sweep needs, from issue #33's measurement:
/// 207 mutants x ~12 s/mutant = ~2500 s, rounded up to the requested floor.
const int _changedSliceFloorSeconds = 3600;

void main() {
  test(
    'scripts/local_ci.sh declares a gate-timeout for the mutation sweep',
    () {
      final lines = File('scripts/local_ci.sh').readAsLinesSync();
      final pattern = RegExp(r'^# *gate-timeout: *[0-9]+');
      String? header;
      for (final line in lines) {
        if (pattern.hasMatch(line)) {
          header = line;
          break;
        }
      }
      expect(
        header,
        isNotNull,
        reason: 'declare `# gate-timeout: <seconds>` in scripts/local_ci.sh',
      );
      final seconds = int.parse(
        RegExp('[0-9]+').firstMatch(header!)!.group(0)!,
      );
      expect(
        seconds,
        greaterThanOrEqualTo(_changedSliceFloorSeconds),
        reason: 'issue #33 measured the changed slice at ~42 minutes',
      );
    },
  );
}
