import 'dart:async';

import 'package:test/test.dart';
import 'package:zuraffa_core/zuraffa_core.dart';
import 'package:zuraffa_graphql/src/cancellation.dart';

void main() {
  group('CancellationScope', () {
    test('completes when the context token is cancelled', () async {
      final context = ZfaContext.root();
      final scope = CancellationScope(context);
      var fired = false;
      unawaited(scope.signal.then((_) => fired = true));
      context.cancellation.cancel();
      await scope.signal;
      expect(fired, isTrue);
      expect(context.abortFailure, isNotNull);
      scope.dispose();
    });

    test('is already complete on a cancelled token', () async {
      final context = ZfaContext.root();
      context.cancellation.cancel();
      final scope = CancellationScope(context);
      await scope.signal;
      scope.dispose();
    });

    test('dispose detaches without firing the signal or the token', () async {
      final context = ZfaContext.root();
      final scope = CancellationScope(context);
      var fired = false;
      unawaited(scope.signal.then((_) => fired = true));
      scope.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(fired, isFalse);
      expect(context.cancellation.isCancelled, isFalse);
    });
  });
}
