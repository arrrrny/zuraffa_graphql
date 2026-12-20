import 'dart:async';

import 'package:test/test.dart';
import 'package:zuraffa_core/zuraffa_core.dart';
import 'package:zuraffa_graphql/src/cancellation.dart';

void main() {
  group('cancellationSignal', () {
    test('completes when the context token is cancelled', () async {
      final context = ZfaContext.root();
      final signal = cancellationSignal(context);
      var fired = false;
      unawaited(signal.then((_) => fired = true));
      context.cancellation.cancel();
      await signal;
      expect(fired, isTrue);
      expect(context.abortFailure, isNotNull);
    });

    test('is already complete on a cancelled token', () async {
      final context = ZfaContext.root();
      context.cancellation.cancel();
      await cancellationSignal(context);
    });
  });
}
