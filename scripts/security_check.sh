#!/usr/bin/env bash
# security_check.sh - static security checks for this package.
#
# These are the invariants a GraphQL driver must never break, checked cheaply
# and deterministically (the CI job adds `dart pub publish --dry-run` and a
# strict analyze):
#
#   1. no dart:mirrors - reflection defeats tree shaking and hides the API;
#   2. no dependency_overrides - a local path override would ship a package
#      built against a checkout that does not exist for consumers;
#   3. no committed credentials - token/private-key shapes in tracked sources;
#   4. no plaintext http endpoints in lib/ - a driver never hardcodes a host,
#      and every caller-supplied endpoint is theirs;
#   5. the lockfile is committed - the release resolves what CI resolved.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

failed=0

report() {
    echo "security_check: $*" >&2
    failed=1
}

if grep -rn "dart:mirrors" lib; then
    report "lib/ imports dart:mirrors"
fi

if grep -n "dependency_overrides" pubspec.yaml; then
    report "pubspec.yaml declares dependency_overrides"
fi

if grep -rEn "(ghp_|gho_|github_pat_|sk-[A-Za-z0-9]{20,}|BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY)" \
    --include='*.dart' --include='*.yaml' --include='*.yml' --include='*.sh' \
    --exclude='security_check.sh' \
    lib test scripts .github pubspec.yaml 2>/dev/null; then
    report "a credential-shaped string is committed"
fi

if grep -rEn "http://" lib; then
    report "lib/ hardcodes a plaintext http endpoint"
fi

if [ ! -f pubspec.lock ]; then
    report "pubspec.lock is not committed"
fi

if [ "$failed" -ne 0 ]; then
    exit 1
fi
echo "security_check: ok"
