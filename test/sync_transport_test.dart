import 'package:test/test.dart';
import 'package:zuraffa_core/zuraffa_core.dart';
import 'package:zuraffa_graphql/testing.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

final class FakeEntity implements ZorphyEntityBase<String> {
  const FakeEntity(this.name);

  final String name;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is FakeEntity && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

final class FakePatch implements ZorphyPatch<FakeEntity> {
  const FakePatch(this.name);

  final String name;

  @override
  bool get isEmpty => false;

  @override
  bool get isNotEmpty => true;

  @override
  Set<String> get changedPaths => <String>{'/name'};

  @override
  Map<String, Object?> toWire() => <String, Object?>{'name': name};

  @override
  FakeEntity apply(FakeEntity target) => FakeEntity(name);

  @override
  ZorphyPatch<FakeEntity> compose(covariant ZorphyPatch<FakeEntity> next) =>
      next;

  @override
  ZorphyPatch<FakeEntity> invert(FakeEntity before) => FakePatch(before.name);
}

GraphqlOperation<String?, ZfaSyncPull<FakeEntity, String>> _pullOperation() {
  return GraphqlOperation<String?, ZfaSyncPull<FakeEntity, String>>(
    document: 'query Pull(\$cursor: String) { pull(cursor: \$cursor) }',
    operationName: 'Pull',
    encodeVariables: (cursor) => <String, Object?>{'cursor': cursor},
    decodeData: (data) => BoundaryOk(
      ZfaSyncPull<FakeEntity, String>(
        patches: <String, ZorphyPatch<FakeEntity>>{
          'e1': FakePatch(data['name']! as String),
        },
        cursor: data['cursor'] as String?,
      ),
    ),
  );
}

GraphqlOperation<GraphqlSyncPushVariables<FakeEntity, String>, void>
_pushOperation() {
  return GraphqlOperation<GraphqlSyncPushVariables<FakeEntity, String>, void>(
    document: 'mutation Push(\$patches: [Patch!]!, \$key: String!) { push }',
    operationName: 'Push',
    kind: GraphqlOperationKind.mutation,
    encodeVariables: (variables) => <String, Object?>{
      'patches': variables.patches.map(
        (key, patch) => MapEntry(key, patch.toWire()),
      ),
      'idempotencyKey': variables.idempotencyKey,
    },
    decodeData: (data) => const BoundaryOk(null),
  );
}

void main() {
  group('GraphqlSyncTransport', () {
    test('remotePatches passes the cursor and decodes the pull', () async {
      final port = RecordingGraphqlPort(
        FakeGraphqlPort(
          response: const GraphqlResponseEnvelope<Object?>(
            data: ZfaSyncPull<FakeEntity, String>(
              patches: <String, ZorphyPatch<FakeEntity>>{
                'e1': FakePatch('pulled'),
              },
              cursor: 'c2',
            ),
          ),
        ),
      );
      final transport = GraphqlSyncTransport<FakeEntity, String>(
        port: port,
        context: ZfaContext.root,
        pullOperation: _pullOperation(),
        pushOperation: _pushOperation(),
      );

      final result = await transport.remotePatches(cursor: 'c1');

      final pull = result.valueOrNull!;
      expect(pull.cursor, 'c2');
      expect(pull.patches['e1']!.toWire(), <String, Object?>{'name': 'pulled'});
      expect(port.calls.single.variables, <String, Object?>{'cursor': 'c1'});
    });

    test(
      'a partial pull carrying a cursor rejection is an Err, not Ok',
      () async {
        final transport = GraphqlSyncTransport<FakeEntity, String>(
          port: FakeGraphqlPort(
            response: const GraphqlResponseEnvelope<Object?>(
              data: ZfaSyncPull<FakeEntity, String>(
                patches: <String, ZorphyPatch<FakeEntity>>{
                  'e1': FakePatch('partial'),
                },
                cursor: 'c2',
              ),
              errors: <GraphqlError>[
                GraphqlError(
                  message: 'stale cursor',
                  extensions: <String, Object?>{'code': 'SYNC_CURSOR_REJECTED'},
                ),
              ],
            ),
          ),
          context: ZfaContext.root,
          pullOperation: _pullOperation(),
          pushOperation: _pushOperation(),
        );

        final result = await transport.remotePatches(cursor: 'c1');

        expect(result.isOk, isFalse);
        expect(result.errorOrNull, isA<SyncCursorRejectedFailure>());
      },
    );

    test('remotePatches without a cursor sends null', () async {
      final port = RecordingGraphqlPort(
        FakeGraphqlPort(
          response: const GraphqlResponseEnvelope<Object?>(
            data: ZfaSyncPull<FakeEntity, String>(
              patches: <String, ZorphyPatch<FakeEntity>>{},
            ),
          ),
        ),
      );
      final transport = GraphqlSyncTransport<FakeEntity, String>(
        port: port,
        context: ZfaContext.root,
        pullOperation: _pullOperation(),
        pushOperation: _pushOperation(),
      );
      await transport.remotePatches();
      expect(port.calls.single.variables, isEmpty);
    });

    test('a pull with no data is a typed failure', () async {
      final transport = GraphqlSyncTransport<FakeEntity, String>(
        port: FakeGraphqlPort(),
        context: ZfaContext.root,
        pullOperation: _pullOperation(),
        pushOperation: _pushOperation(),
      );
      final result = await transport.remotePatches();
      expect(result.errorOrNull, isA<UnexpectedFailure>());
    });

    test('a pull failure passes through', () async {
      final transport = GraphqlSyncTransport<FakeEntity, String>(
        port: FakeGraphqlPort(failure: const NetworkFailure(message: 'reset')),
        context: ZfaContext.root,
        pullOperation: _pullOperation(),
        pushOperation: _pushOperation(),
      );
      final result = await transport.remotePatches();
      expect(result.errorOrNull, isA<NetworkFailure>());
    });

    test('push sends the patches and the idempotency key', () async {
      final port = RecordingGraphqlPort(FakeGraphqlPort());
      final transport = GraphqlSyncTransport<FakeEntity, String>(
        port: port,
        context: ZfaContext.root,
        pullOperation: _pullOperation(),
        pushOperation: _pushOperation(),
      );

      final result = await transport.push(<String, ZorphyPatch<FakeEntity>>{
        'e1': const FakePatch('local'),
      }, idempotencyKey: 'batch-1');

      expect(result.isOk, isTrue);
      expect(port.calls.single.variables, <String, Object?>{
        'patches': <String, Object?>{
          'e1': <String, Object?>{'name': 'local'},
        },
        'idempotencyKey': 'batch-1',
      });
    });

    test('a push failure passes through', () async {
      final transport = GraphqlSyncTransport<FakeEntity, String>(
        port: FakeGraphqlPort(
          failure: const ConflictFailure(message: 'conflict'),
        ),
        context: ZfaContext.root,
        pullOperation: _pullOperation(),
        pushOperation: _pushOperation(),
      );
      final result = await transport.push(
        <String, ZorphyPatch<FakeEntity>>{},
        idempotencyKey: 'batch-1',
      );
      expect(result.errorOrNull, isA<ConflictFailure>());
    });

    test('a partial push carrying an error is an Err, not Ok', () async {
      final transport = GraphqlSyncTransport<FakeEntity, String>(
        port: FakeGraphqlPort(
          response: const GraphqlResponseEnvelope<Object?>(
            data: null,
            errors: <GraphqlError>[
              GraphqlError(
                message: 'conflict',
                extensions: <String, Object?>{'code': 'CONFLICT'},
              ),
            ],
          ),
        ),
        context: ZfaContext.root,
        pullOperation: _pullOperation(),
        pushOperation: _pushOperation(),
      );

      final result = await transport.push(<String, ZorphyPatch<FakeEntity>>{
        'e1': const FakePatch('local'),
      }, idempotencyKey: 'batch-1');

      expect(result.isOk, isFalse);
      expect(result.errorOrNull, isA<ConflictFailure>());
    });
  });
}
