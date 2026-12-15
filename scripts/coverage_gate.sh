#!/usr/bin/env bash
# coverage_gate.sh - run the suite under coverage and enforce 100% line
# coverage over lib/.
#
# The threshold is the issue's gate (#11): every line of the protocol driver is
# reachable from a test, so a line with zero hits is a hole, not a style choice.
# The check itself lives in coverage_check.dart so the lcov parsing is one
# tested Dart file instead of awk.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

JOBS="${TEST_CONCURRENCY:-2}"
rm -rf coverage
dart test -j "$JOBS" --coverage=coverage
dart run coverage:format_coverage \
    --lcov \
    --in=coverage \
    --out=coverage/lcov.info \
    --report-on=lib \
    --packages=.dart_tool/package_config.json
dart run scripts/coverage_check.dart coverage/lcov.info
