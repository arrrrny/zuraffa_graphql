import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

import 'wire_matrix.dart';

void main() {
  group('GraphqlError', () {
    test('decodes a full error entry through the generated codec', () {
      final error = GraphqlError.fromWire(<String, Object?>{
        'message': 'not allowed',
        'path': <Object?>['product', 'name'],
        'locations': <Object?>[
          <String, Object?>{'line': 2, 'column': 5},
        ],
        'extensions': <String, Object?>{'code': 'FORBIDDEN'},
      }).getOrThrow();
      expect(error.message, 'not allowed');
      expect(error.path, <Object?>['product', 'name']);
      expect(error.locations.single.line, 2);
      expect(error.locations.single.column, 5);
      expect(error.code, 'FORBIDDEN');
      expect(error.toString(), contains('not allowed'));
    });

    test('missing optional fields decode to their defaults', () {
      final error = GraphqlError.fromWire(<String, Object?>{'message': 'bare'})
          .getOrThrow();
      expect(error.path, isEmpty);
      expect(error.locations, isEmpty);
      expect(error.extensions, isEmpty);
      expect(error.code, isNull);
    });

    test('mistyped fields are boundary violations, not throws', () {
      final result = GraphqlError.fromWire(<String, Object?>{
        'message': 42,
        'path': 'not-a-list',
        'locations': 'not-a-list',
        'extensions': <Object?>['not-a-map'],
      });
      expect(result, isA<BoundaryErr<GraphqlError>>());
      expect(result.isOk, isFalse);
      expect(result.getOrThrow, throwsStateError);
    });

    test('a bad location names its nested pointer', () {
      final result = GraphqlError.fromWire(<String, Object?>{
        'message': 'bad location',
        'locations': <Object?>[
          <String, Object?>{'line': 'x', 'column': null},
        ],
      });
      expect(result, isA<BoundaryErr<GraphqlError>>());
      final violations = (result as BoundaryErr<GraphqlError>).violations;
      expect(
        violations.any((violation) => violation.path.startsWith('/locations')),
        isTrue,
      );
    });
  });

  wireMatrix<GraphqlError>(
    name: 'GraphqlError',
    baseline: const GraphqlError(
      message: 'boom',
      path: <Object?>['a', 1, null],
      locations: <GraphqlSourceLocation>[
        GraphqlSourceLocation(line: 1, column: 2),
      ],
      extensions: <String, Object?>{'code': 'X'},
    ),
    encode: (value) => value.toWire(),
    decode: GraphqlError.fromWire,
    mutate: (value) => value.copyWith(message: 'other'),
    mock: GraphqlErrorMockData.single,
  );
}
