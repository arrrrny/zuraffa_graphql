import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

void main() {
  GraphqlOperation<Map<String, Object?>, String> mapOperation({
    GraphqlOperationKind kind = GraphqlOperationKind.query,
    bool? retryable,
  }) {
    return GraphqlOperation<Map<String, Object?>, String>(
      document: 'query Q { name }',
      kind: kind,
      retryable: retryable,
      decodeData: (data) => BoundaryOk(data['name']! as String),
    );
  }

  group('GraphqlOperation', () {
    test('carries the pre-printed document and operation name', () {
      const operation = GraphqlOperation<void, String>(
        document: 'query Q { name }',
        operationName: 'Q',
        decodeData: _decodeName,
      );
      expect(operation.document, 'query Q { name }');
      expect(operation.operationName, 'Q');
      expect(operation.kind, GraphqlOperationKind.query);
    });

    test('encodes null variables to the empty map', () {
      expect(mapOperation().encode(null), isEmpty);
    });

    test('passes a Map<String, Object?> through unchanged', () {
      final variables = <String, Object?>{'id': 7};
      expect(mapOperation().encode(variables), same(variables));
    });

    test('uses encodeVariables for a non-map variable type', () {
      final operation = GraphqlOperation<int, String>(
        document: 'query Q(\$id: Int!) { name(id: \$id) }',
        encodeVariables: (id) => <String, Object?>{'id': id},
        decodeData: _decodeName,
      );
      expect(operation.encode(3), <String, Object?>{'id': 3});
    });

    test('throws ArgumentError for a non-map variable without an encoder', () {
      const operation = GraphqlOperation<int, String>(
        document: 'query Q { name }',
        decodeData: _decodeName,
      );
      expect(
        () => operation.encode(3),
        throwsA(
          isA<ArgumentError>()
              .having((error) => error.name, 'name', 'variables')
              .having((error) => error.invalidValue, 'invalidValue', 3)
              .having(
                (error) => error.message,
                'message',
                contains('non-map variable type'),
              ),
        ),
      );
    });

    test('queries are idempotent, mutations are not', () {
      expect(mapOperation().isIdempotent, isTrue);
      expect(
        mapOperation(kind: GraphqlOperationKind.mutation).isIdempotent,
        isFalse,
      );
      expect(
        mapOperation(kind: GraphqlOperationKind.subscription).isIdempotent,
        isFalse,
      );
    });

    test('retryable overrides the kind default in both directions', () {
      expect(
        mapOperation(
          kind: GraphqlOperationKind.mutation,
          retryable: true,
        ).isIdempotent,
        isTrue,
      );
      expect(mapOperation(retryable: false).isIdempotent, isFalse);
    });

    test('decodeData answers a boundary result', () {
      final decoded = mapOperation().decodeData(<String, Object?>{
        'name': 'zuraffa',
      });
      expect(decoded, isA<BoundaryOk<String>>());
      expect(decoded.valueOrNull, 'zuraffa');
    });
  });
}

ZorphyBoundaryResult<String> _decodeName(Map<String, Object?> data) =>
    BoundaryOk(data['name']! as String);
