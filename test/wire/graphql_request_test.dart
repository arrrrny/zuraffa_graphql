import 'package:test/test.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

import 'wire_matrix.dart';

void main() {
  group('GraphqlRequest', () {
    const request = GraphqlRequest(
      document: 'query Q { name }',
      operationName: 'Q',
      kind: GraphqlOperationKind.mutation,
      variables: <String, Object?>{'id': 1},
      headers: <String, String>{'x-a': '1'},
      extensions: <String, Object?>{'e': true},
      idempotent: false,
    );

    test('toWire carries the wire fields under their wire keys', () {
      expect(request.toWire(), <String, Object?>{
        'query': 'query Q { name }',
        'operationName': 'Q',
        'variables': <String, Object?>{'id': 1},
        'extensions': <String, Object?>{'e': true},
      });
    });

    test('toWire never leaks transport metadata', () {
      final wire = request.toWire();
      expect(wire.containsKey('headers'), isFalse);
      expect(wire.containsKey('kind'), isFalse);
      expect(wire.containsKey('uploads'), isFalse);
      expect(wire.containsKey('idempotent'), isFalse);
      expect(wire.containsKey('document'), isFalse);
    });

    test('copyWith replaces only the given fields', () {
      final copy = request.copyWith(
        operationName: 'R',
        headers: <String, String>{'x-b': '2'},
      );
      expect(copy.operationName, 'R');
      expect(copy.headers, <String, String>{'x-b': '2'});
      expect(copy.document, request.document);
      expect(copy.kind, request.kind);
      expect(copy.variables, request.variables);
      expect(copy.extensions, request.extensions);
      expect(copy.uploads, isEmpty);
      expect(copy.idempotent, isFalse);
    });

    test('copyWith keeps every field when given nothing', () {
      final copy = request.copyWith();
      expect(copy.document, request.document);
      expect(copy.operationName, request.operationName);
      expect(copy.kind, request.kind);
      expect(copy.variables, request.variables);
      expect(copy.headers, request.headers);
      expect(copy.extensions, request.extensions);
      expect(copy.idempotent, request.idempotent);
    });

    test('copyWith can clear a nullable field', () {
      expect(request.copyWith(operationName: null).operationName, isNull);
    });
  });

  wireMatrix<GraphqlRequest>(
    name: 'GraphqlRequest',
    baseline: const GraphqlRequest(
      document: 'query Q { name }',
      operationName: 'Q',
      variables: <String, Object?>{'id': 1},
      extensions: <String, Object?>{'e': true},
    ),
    encode: (value) => value.toWire(),
    decode: GraphqlRequest.fromWire,
    mutate: (value) => value.copyWith(operationName: 'R'),
    mock: GraphqlRequestMockData.single,
    valueRoundTrip: false,
  );
}
