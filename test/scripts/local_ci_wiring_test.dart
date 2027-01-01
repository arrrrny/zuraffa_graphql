// Tests for the CI-standardization wiring (issue #41, arrrrny/zuraffa_graphql).
//
// Pins the contract the issue sets:
//   * scripts/zci_engine.sh exists, is executable, and carries the canonical
//     zuraffa_ci guard (ZURAFFA_CI_VERSION pin, satisfaction via
//     `zci version --satisfies`, activation remedy);
//   * scripts/local_ci.sh sources that engine, guards ZURAFFA_CI_VERSION
//     defaulting to ^1.5.8, and delegates to zuraffa_ci:local_ci, still
//     declaring its gate-timeout budget;
//   * .github/workflows/ci.yml calls arrrrny/zuraffa_ci reusable-dart.yml
//     pinned to a full commit SHA and keeps every repo-specific gate
//     (coverage floor, security, proof chain, mutation shards).
//
// Hermetic: these read the wired files and their modes; they do not invoke the
// engine (which needs a globally activated zuraffa_ci) and need no network.
import 'dart:io';

import 'package:test/test.dart';

String _read(String rel) => File(rel).readAsStringSync();

bool _executable(String rel) {
  // Any execute bit (owner|group|other) == 0o111 == 0x49.
  return (File(rel).statSync().mode & 0x49) != 0;
}

void main() {
  group('CI standardization wiring (issue #41)', () {
    test(
      'scripts/zci_engine.sh exists, is executable, and is the canonical guard',
      () {
        expect(
          File('scripts/zci_engine.sh').existsSync(),
          isTrue,
          reason: 'scripts/zci_engine.sh must exist',
        );
        expect(
          _executable('scripts/zci_engine.sh'),
          isTrue,
          reason: 'scripts/zci_engine.sh must be executable (mode +x)',
        );
        final body = _read('scripts/zci_engine.sh');
        expect(body, contains('zci_engine_guard'));
        expect(body, contains('ZURAFFA_CI_VERSION'));
        expect(body, contains('zci version --satisfies'));
        expect(body, contains('zci_engine_pin'));
      },
    );

    test(
      'scripts/local_ci.sh sources the engine, guards the pin, and delegates',
      () {
        final body = _read('scripts/local_ci.sh');
        expect(
          body,
          contains('scripts/zci_engine.sh'),
          reason: 'local_ci.sh must source scripts/zci_engine.sh',
        );
        expect(
          body,
          contains('zci_engine_guard || exit 2'),
          reason: 'local_ci.sh must run zci_engine_guard || exit 2',
        );
        expect(
          body,
          contains('zuraffa_ci:local_ci'),
          reason: 'local_ci.sh must delegate to zuraffa_ci:local_ci',
        );
        expect(
          _executable('scripts/local_ci.sh'),
          isTrue,
          reason: 'scripts/local_ci.sh must stay executable',
        );
      },
    );

    test('scripts/local_ci.sh defaults the engine pin to ^1.5.8 and keeps the gate budget', () {
      final body = _read('scripts/local_ci.sh');
      expect(
        body,
        contains(r': "${ZURAFFA_CI_VERSION:=^1.5.8}"'),
        reason: 'ZURAFFA_CI_VERSION must default to ^1.5.8',
      );
      expect(
        body,
        contains('# gate-timeout:'),
        reason: 'the gate-timeout header the merge pipeline reads',
      );
    });

    test('ci.yml calls reusable-dart.yml pinned to a full commit SHA', () {
      final body = _read('.github/workflows/ci.yml');
      expect(
        body,
        contains('arrrrny/zuraffa_ci/.github/workflows/reusable-dart.yml@'),
      );
      expect(
        RegExp(r'reusable-dart\.yml@[0-9a-f]{40}').hasMatch(body),
        isTrue,
        reason: 'the reusable workflow must be pinned to a full commit SHA',
      );
    });

    test('ci.yml preserves every repo-specific gate', () {
      final body = _read('.github/workflows/ci.yml');
      expect(
        body,
        contains('coverage_gate.sh'),
        reason: 'the 100% line-coverage gate must be preserved',
      );
      expect(
        body,
        contains('coverage_floor_check.dart'),
        reason: 'the coverage-floor ratchet must be preserved',
      );
      expect(
        body,
        contains('security_check.sh'),
        reason: 'the security job must be preserved',
      );
      expect(
        body,
        contains('dart run api_summary --check'),
        reason: 'the canonical api_summary gate must be preserved',
      );
      expect(
        body,
        contains('zfa proof check'),
        reason: 'the proof-chain/TDD job must be preserved',
      );
      final mutation = _read('.github/workflows/mutation.yml');
      expect(
        mutation,
        contains('mutation_gate.sh'),
        reason: 'the mutation shards must be preserved',
      );
    });

    test('the hand-rolled API snapshot tool is gone', () {
      expect(
        File('scripts/api_snapshot.dart').existsSync(),
        isFalse,
        reason: 'scripts/api_snapshot.dart must be deleted: api_summary is the single owner of api.txt',
      );
      expect(
        File('api.txt').readAsStringSync(),
        contains('(class extends Object implements GraphqlPort, final)'),
        reason:
            'api.txt must be regenerated by api_summary with faithful clauses',
      );
    });
  });
}
