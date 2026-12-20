import 'package:test/test.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

import 'wire_matrix.dart';

void main() {
  group('GraphqlUpload', () {
    test('defaults the filename and carries the bytes', () {
      const upload = GraphqlUpload(path: 'variables.file', bytes: <int>[1, 2]);
      expect(upload.filename, 'file');
      expect(upload.toWire(), <String, Object?>{
        'path': 'variables.file',
        'bytes': <int>[1, 2],
        'filename': 'file',
      });
    });
  });

  wireMatrix<GraphqlUpload>(
    name: 'GraphqlUpload',
    baseline: const GraphqlUpload(
      path: 'variables.file',
      bytes: <int>[1, 2, 3],
    ),
    encode: (value) => value.toWire(),
    decode: GraphqlUpload.fromWire,
    mutate: (value) => value.copyWith(filename: 'other.bin'),
    mock: GraphqlUploadMockData.single,
  );
}
