import 'package:test/test.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

import 'wire_matrix.dart';

void main() {
  group('GraphqlSourceLocation', () {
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
    });

    test('toWire writes both coordinates', () {
      expect(const GraphqlSourceLocation(line: 1, column: 2).toWire(), {
        'line': 1,
        'column': 2,
      });
    });
  });

  wireMatrix<GraphqlSourceLocation>(
    name: 'GraphqlSourceLocation',
    baseline: const GraphqlSourceLocation(line: 2, column: 5),
    encode: (value) => value.toWire(),
    decode: GraphqlSourceLocation.fromWire,
    mutate: (value) => value.copyWith(line: 3),
    mock: GraphqlSourceLocationMockData.single,
  );
}
