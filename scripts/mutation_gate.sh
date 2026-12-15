#!/usr/bin/env bash
# mutation_gate.sh - the 100% mutation gate over lib/, via the fleet engine.
#
# Every argument is forwarded to zuraffa_mutation_gate:zmutation_gate, so CI
# can shard the sweep (`--shard 2/4`) while a local run sweeps the whole scope.
# The scope and the test command it mutates live in mutation-scope.xml.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
exec dart run zuraffa_mutation_gate:zmutation_gate "$@"
