import 'package:test/test.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

void main() {
  group('GraphqlError', () {
    test('decodes a full error entry', () {
      final error = GraphqlError.fromJson(<String, Object?>{
        'message': 'not allowed',
        'path': <Object?>['product', 'name'],
        'locations': <Object?>[
          <String, Object?>{'line': 2, 'column': 5},
        ],
        'extensions': <String, Object?>{'code': 'FORBIDDEN'},
      });
      expect(error.message, 'not allowed');
      expect(error.path, <Object?>['product', 'name']);
      expect(error.locations.single.line, 2);
      expect(error.locations.single.column, 5);
      expect(error.code, 'FORBIDDEN');
      expect(error.toString(), '[FORBIDDEN] not allowed');
    });

    test('tolerates a non-map entry instead of dropping it', () {
      final error = GraphqlError.fromJson('boom');
      expect(error.message, contains('Malformed GraphQL error'));
      expect(error.path, isEmpty);
      expect(error.locations, isEmpty);
      expect(error.extensions, isEmpty);
      expect(error.code, isNull);
    });

    test('tolerates missing and mistyped fields', () {
      final error = GraphqlError.fromJson(<Object?, Object?>{
        'message': 42,
        'path': 'not-a-list',
        'locations': 'not-a-list',
        'extensions': <Object?>['not-a-map'],
      });
      expect(error.message, 'Unknown GraphQL error');
      expect(error.path, isEmpty);
      expect(error.locations, isEmpty);
      expect(error.extensions, isEmpty);
      expect(error.toString(), 'Unknown GraphQL error');
    });

    test('decodes a malformed location entry defensively', () {
      final error = GraphqlError.fromJson(<String, Object?>{
        'message': 'bad location',
        'locations': <Object?>[
          'nope',
          <String, Object?>{'line': 'x', 'column': null},
          <String, Object?>{'line': 4, 'column': 9},
        ],
      });
      expect(error.locations, hasLength(3));
      expect(error.locations[0].line, 0);
      expect(error.locations[0].column, 0);
      expect(error.locations[1].line, 0);
      expect(error.locations[1].column, 0);
      expect(
        error.locations[2],
        const GraphqlSourceLocation(line: 4, column: 9),
      );
    });

    test('toJson round-trips the carried fields', () {
      const error = GraphqlError(
        message: 'nope',
        path: <Object?>['a'],
        locations: <GraphqlSourceLocation>[
          GraphqlSourceLocation(line: 1, column: 2),
        ],
        extensions: <String, Object?>{'code': 'X'},
      );
      expect(error.toJson(), <String, Object?>{
        'message': 'nope',
        'path': <Object?>['a'],
        'locations': <Object?>[
          <String, Object?>{'line': 1, 'column': 2},
        ],
        'extensions': <String, Object?>{'code': 'X'},
      });
      expect(const GraphqlError(message: 'm').toJson(), <String, Object?>{
        'message': 'm',
      });
    });

    test('locations are value objects', () {
      expect(
        const GraphqlSourceLocation(line: 1, column: 2),
        const GraphqlSourceLocation(line: 1, column: 2),
      );
      expect(
        const GraphqlSourceLocation(line: 1, column: 2).hashCode,
        const GraphqlSourceLocation(line: 1, column: 2).hashCode,
      );
      expect(
        const GraphqlSourceLocation(line: 1, column: 2),
        isNot(const GraphqlSourceLocation(line: 1, column: 3)),
      );
      expect(
        const GraphqlSourceLocation(line: 1, column: 2).toJson(),
        <String, Object?>{'line': 1, 'column': 2},
      );
      expect(
        const GraphqlSourceLocation(line: 1, column: 2).hashCode,
        Object.hash(1, 2),
      );
    });
  });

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

    test('toJson carries the wire fields', () {
      expect(request.toJson(), <String, Object?>{
        'query': 'query Q { name }',
        'operationName': 'Q',
        'variables': <String, Object?>{'id': 1},
        'extensions': <String, Object?>{'e': true},
      });
    });

    test('toJson omits empty optional fields', () {
      const bare = GraphqlRequest(document: 'query { x }');
      expect(bare.toJson(), <String, Object?>{'query': 'query { x }'});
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
  });

  group('GraphqlWireResponse', () {
    test('decodes data, errors and extensions', () {
      final response = GraphqlWireResponse.fromJson(
        <String, Object?>{
          'data': <String, Object?>{'name': 'x'},
          'errors': <Object?>[
            <String, Object?>{'message': 'partial'},
          ],
          'extensions': <String, Object?>{'cost': 1},
        },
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
      final response = GraphqlWireResponse.fromJson(<String, Object?>{});
      expect(response.data, isNull);
      expect(response.errors, isEmpty);
      expect(response.extensions, isEmpty);
      expect(response.hasErrors, isFalse);
      expect(response.headers, isEmpty);
      expect(response.statusCode, isNull);
    });

    test('tolerates mistyped members', () {
      final response = GraphqlWireResponse.fromJson(<Object?, Object?>{
        'data': <Object?>[],
        'errors': 'nope',
        'extensions': 3,
      });
      expect(response.data, isNull);
      expect(response.errors, isEmpty);
      expect(response.extensions, isEmpty);
    });

    test('a non-map body is a protocol error', () {
      expect(
        () => GraphqlWireResponse.fromJson(<Object?>[]),
        throwsFormatException,
      );
      expect(() => GraphqlWireResponse.fromJson(null), throwsFormatException);
    });

    test('keys are stringified', () {
      final response = GraphqlWireResponse.fromJson(<Object?, Object?>{
        'data': <Object?, Object?>{1: 'one'},
        'extensions': <Object?, Object?>{2: 'two'},
      });
      expect(response.data, <String, Object?>{'1': 'one'});
      expect(response.extensions, <String, Object?>{'2': 'two'});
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
}
