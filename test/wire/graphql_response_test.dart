import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

import 'wire_matrix.dart';

void main() {
  group('GraphqlWireResponse', () {
    test('decodes data, errors and extensions', () {
      final response =
          GraphqlWireResponse.fromWire(<String, Object?>{
            'data': <String, Object?>{'name': 'x'},
            'errors': <Object?>[
              <String, Object?>{'message': 'partial'},
            ],
            'extensions': <String, Object?>{'cost': 1},
          }).getOrThrow().copyWith(
            headers: <String, String>{'vendure-auth-token': 'abc'},
            statusCode: 200,
          );
      expect(response.data, <String, Object?>{'name': 'x'});
      expect(response.hasErrors, isTrue);
      expect(response.errors.single.message, 'partial');
      expect(response.extensions, <String, Object?>{'cost': 1});
      expect(response.headers, <String, String>{'vendure-auth-token': 'abc'});
      expect(response.statusCode, 200);
    });

    test('tolerates a bare object', () {
      final response = GraphqlWireResponse.fromWire(<String, Object?>{})
          .getOrThrow();
      expect(response.data, isNull);
      expect(response.errors, isEmpty);
      expect(response.extensions, isEmpty);
      expect(response.hasErrors, isFalse);
      expect(response.headers, isEmpty);
      expect(response.statusCode, isNull);
    });

    test('mistyped members are boundary violations', () {
      final result = GraphqlWireResponse.fromWire(<String, Object?>{
        'data': <Object?>[],
        'errors': 'nope',
        'extensions': 3,
      });
      expect(result, isA<BoundaryErr<GraphqlWireResponse>>());
      expect(result.getOrThrow, throwsStateError);
    });

    test('a strict decode rejects an unknown top-level key', () {
      final result = GraphqlWireResponse.fromWire(<String, Object?>{
        'data': <String, Object?>{},
        'hasNext': true,
      }, mode: ZorphyWireMode.strict);
      expect(result, isA<BoundaryErr<GraphqlWireResponse>>());
      expect(
        (result as BoundaryErr<GraphqlWireResponse>).violations.single.path,
        '/hasNext',
      );
    });
  });

  group('GraphqlResponseEnvelope', () {
    test('cast narrows the data and keeps the rest', () {
      const envelope = GraphqlResponseEnvelope<Object?>(
        data: 'value',
        errors: <GraphqlError>[GraphqlError(message: 'e')],
        extensions: <String, Object?>{'x': 1},
        headers: <String, String>{'h': 'v'},
        statusCode: 201,
      );
      final cast = envelope.cast<String>();
      expect(cast.data, 'value');
      expect(cast.errors.single.message, 'e');
      expect(cast.extensions, <String, Object?>{'x': 1});
      expect(cast.headers, <String, String>{'h': 'v'});
      expect(cast.statusCode, 201);
      expect(cast.hasErrors, isTrue);
    });

    test('cast keeps null data', () {
      const envelope = GraphqlResponseEnvelope<Object?>();
      expect(envelope.cast<String>().data, isNull);
      expect(envelope.hasErrors, isFalse);
    });

    test('cast rejects a mismatched type', () {
      const envelope = GraphqlResponseEnvelope<Object?>(data: 1);
      expect(() => envelope.cast<String>(), throwsA(isA<TypeError>()));
    });
  });

  wireMatrix<GraphqlWireResponse>(
    name: 'GraphqlWireResponse (populated)',
    baseline: const GraphqlWireResponse(
      data: <String, Object?>{'name': 'x'},
      errors: <GraphqlError>[GraphqlError(message: 'e')],
      extensions: <String, Object?>{'cost': 1},
    ),
    encode: (value) => value.toWire(),
    decode: GraphqlWireResponse.fromWire,
    mutate: (value) => value.copyWith(extensions: <String, Object?>{'cost': 2}),
    mock: GraphqlWireResponseMockData.single,
    valueRoundTrip: false,
  );

  wireMatrix<GraphqlWireResponse>(
    name: 'GraphqlWireResponse (nullable data)',
    baseline: const GraphqlWireResponse(),
    encode: (value) => value.toWire(),
    decode: GraphqlWireResponse.fromWire,
    mutate: (value) => value.copyWith(data: <String, Object?>{}),
    mock: GraphqlWireResponseMockData.single,
    valueRoundTrip: false,
  );
}
