import 'package:test/test.dart';
import 'package:zuraffa_core/zuraffa_core.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

final class _FakeTransport implements GraphqlTransport {
  int closeCount = 0;
  bool throwOnClose = false;
  Object? closeError;

  @override
  Future<Result<GraphqlWireResponse, AppFailure>> send(
    GraphqlRequest request, {
    required ZfaContext context,
  }) async => const Ok(GraphqlWireResponse());

  @override
  Stream<Result<GraphqlWireResponse, AppFailure>> subscribe(
    GraphqlRequest request, {
    required ZfaContext context,
  }) => Stream<Result<GraphqlWireResponse, AppFailure>>.value(
    const Ok(GraphqlWireResponse()),
  );

  @override
  Future<void> close() async {
    closeCount++;
    if (closeError != null) throw closeError!;
    if (throwOnClose) throw StateError('close failed');
  }
}

void main() {
  group('GraphqlModule', () {
    test('exposes a stable id and no dependencies', () {
      final module = GraphqlModule(transport: _FakeTransport());
      expect(module.id, 'zuraffa_graphql');
      expect(module.dependsOn, isEmpty);
    });

    test('start builds the port and answers Ok', () async {
      final module = GraphqlModule(transport: _FakeTransport());
      final result = await module.start(ZfaContext.root());
      expect(result.isOk, isTrue);
      expect(module.port, isA<GraphqlClient>());
      expect(module.port, same(module.port));
      await module.stop();
    });

    test('the default phases are no-ops', () {
      final module = GraphqlModule(transport: _FakeTransport());
      module.registerDescriptors(ZfaTypeRegistry());
      module.configure(ZfaBootstrapBuilder());
    });

    test('start answers Err when the context is already aborted', () async {
      final module = GraphqlModule(transport: _FakeTransport());
      final token = CancellationToken()..cancel('operator');
      final result = await module.start(ZfaContext.root(cancellation: token));
      expect(result.errorOrNull, isA<CancelledFailure>());
      await module.stop();
    });

    test('stop closes the owned transport exactly once', () async {
      final transport = _FakeTransport();
      final module = GraphqlModule(transport: transport);
      await module.start(ZfaContext.root());
      await module.stop();
      await module.stop();
      expect(transport.closeCount, 1);
    });

    test('a shared transport is left open on request', () async {
      final transport = _FakeTransport();
      final module = GraphqlModule(
        transport: transport,
        closeTransportOnStop: false,
      );
      await module.start(ZfaContext.root());
      await module.stop();
      expect(transport.closeCount, 0);
    });

    test('stop swallows a close failure', () async {
      final transport = _FakeTransport()..throwOnClose = true;
      final module = GraphqlModule(transport: transport);
      await module.start(ZfaContext.root());
      await expectLater(module.stop(), completes);
      expect(transport.closeCount, 1);
    });

    test('a stopped module exposes no port', () async {
      final module = GraphqlModule(transport: _FakeTransport());
      await module.start(ZfaContext.root());
      await module.stop();
      expect(() => module.port, throwsStateError);
    });

    test('start after stop answers a typed Err', () async {
      final module = GraphqlModule(transport: _FakeTransport());
      await module.start(ZfaContext.root());
      await module.stop();
      final result = await module.start(ZfaContext.root());
      expect(result.errorOrNull, isA<UnexpectedFailure>());
    });

    test('stop swallows an AppFailure close', () async {
      final transport = _FakeTransport()
        ..closeError = AppFailure.timeout(message: 'close boom');
      final module = GraphqlModule(transport: transport);
      await module.start(ZfaContext.root());
      await expectLater(module.stop(), completes);
      expect(transport.closeCount, 1);
    });

    test('stop swallows an arbitrary-Object close', () async {
      final transport = _FakeTransport()..closeError = 'boom';
      final module = GraphqlModule(transport: transport);
      await module.start(ZfaContext.root());
      await expectLater(module.stop(), completes);
      expect(transport.closeCount, 1);
    });
  });
}
