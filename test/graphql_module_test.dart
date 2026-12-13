import 'package:graphql_plus/graphql_plus.dart' as gp;
import 'package:test/test.dart';
import 'package:zuraffa_core/zuraffa_core.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

void main() {
  group('GraphqlModule', () {
    test('exposes a stable id and no dependencies', () {
      final module = GraphqlModule();
      expect(module.id, 'zuraffa_graphql');
      expect(module.dependsOn, isEmpty);
    });

    test('start builds the client from config and answers Ok', () async {
      final module = GraphqlModule(
        config: const GraphQLClientConfig(
          endpoint: 'https://example.com/graphql',
        ),
      );
      final result = await module.start(ZfaContext.root());
      expect(result.isOk, true);
      await module.stop();
    });

    test('start answers Err when the context is already aborted', () async {
      final module = GraphqlModule(
        config: const GraphQLClientConfig(
          endpoint: 'https://example.com/graphql',
        ),
      );
      final cancellation = CancellationToken()..cancel('operator');
      final result = await module.start(
        ZfaContext.root(cancellation: cancellation),
      );
      expect(result.isErr, true);
      expect(result.errorOrNull, isA<CancelledFailure>());
      await module.stop();
    });

    test('stop is idempotent', () async {
      final module = GraphqlModule(
        config: const GraphQLClientConfig(
          endpoint: 'https://example.com/graphql',
        ),
      );
      await module.start(ZfaContext.root());
      await module.stop();
      await module.stop();
    });

    test('client throws when neither a client nor a config is supplied', () {
      final module = GraphqlModule();
      expect(() => module.client, throwsStateError);
    });
  });

  group('GraphqlClientAdapter', () {
    test(
      'query answers Err without touching the client when aborted',
      () async {
        final adapter = GraphqlClientAdapter(
          gp.GraphQLClient(
            link: gp.HttpLink('http://127.0.0.1:1/graphql'),
            cache: gp.GraphQLCache(),
          ),
        );
        final cancellation = CancellationToken()..cancel('operator');
        final result = await adapter.query<Map<String, dynamic>>(
          'query { hello }',
          context: ZfaContext.root(cancellation: cancellation),
          parse: (data) => data,
        );
        expect(result.isErr, true);
        expect(result.errorOrNull, isA<CancelledFailure>());
      },
    );
  });
}
