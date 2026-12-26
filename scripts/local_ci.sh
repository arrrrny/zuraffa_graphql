#!/usr/bin/env bash
# gate-timeout: 5400
# local_ci.sh — run THIS repository's CI gate locally through the standardized
# zuraffa_ci engine, with the engine version guarded.
#
# Standardized onto zuraffa_ci ^1.5.8 (issue #41): this no longer embeds a
# runner — it sources the canonical engine guard, ensures a zuraffa_ci that
# satisfies ZURAFFA_CI_VERSION is globally activated, and delegates to
# `zuraffa_ci:local_ci`, which reads .github/workflows at run time (so the
# local gate cannot drift from CI). The `# gate-timeout:` header is read by
# forklift's gate-run.sh (forklift docs/forklift-scripts.md); the per-step
# ceiling is raised for long mutation shards, as in the canonical
# zuraffa_core wrapper.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PATH="${PUB_CACHE:-$HOME/.pub-cache}/bin:$PATH"
export PATH

# The engine pin this repo standardizes on (issue #41: ^1.5.8).
: "${ZURAFFA_CI_VERSION:=^1.5.8}"
export ZURAFFA_CI_VERSION

# Per-step hard ceiling. zuraffa_ci defaults one step to 45m, below one
# changed-slice mutation sweep (~42m measured, issue #33); raise it for a gate
# invocation. A caller-supplied --step-timeout/--timeout wins.
STEP_TIMEOUT_DEFAULT=18000
step_timeout_args=()
if [ $# -eq 0 ] || [ "${1#-}" != "$1" ]; then
    has_timeout=0
    for arg in "$@"; do
        case "$arg" in
            --step-timeout|--step-timeout=*|--timeout|--timeout=*) has_timeout=1 ;;
        esac
    done
    if [ "$has_timeout" -eq 0 ]; then
        step_timeout_args=(--step-timeout "$STEP_TIMEOUT_DEFAULT")
    fi
fi

. "$ROOT_DIR/scripts/zci_engine.sh"
zci_engine_guard || exit 2
cd "$ROOT_DIR"
exec dart pub global run zuraffa_ci:local_ci --repo "$ROOT_DIR" \
    ${step_timeout_args[@]+"${step_timeout_args[@]}"} "$@"
