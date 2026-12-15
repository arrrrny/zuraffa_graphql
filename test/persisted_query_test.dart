import 'package:test/test.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

void main() {
  group('GraphqlPersistedQuery.sha256Hex', () {
    // FIPS 180-4 / NIST known-answer vectors.
    test('known-answer vectors', () {
      expect(
        GraphqlPersistedQuery.sha256Hex(''),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        GraphqlPersistedQuery.sha256Hex('abc'),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        GraphqlPersistedQuery.sha256Hex(
          'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq',
        ),
        '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      );
      expect(
        GraphqlPersistedQuery.sha256Hex(
          'The quick brown fox jumps over the lazy dog',
        ),
        'd7a8fbb307d7809469ca9abcb0082e4f8d5651e46d3cdb762d02d0bf37c9e592',
      );
    });

    test('is stable and hex-shaped', () {
      const document = 'query Q { product { id name } }';
      final first = GraphqlPersistedQuery.sha256Hex(document);
      final second = GraphqlPersistedQuery.sha256Hex(document);
      expect(first, second);
      expect(first, hasLength(64));
      expect(first, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(first, isNot(GraphqlPersistedQuery.sha256Hex('$document ')));
    });

    test('handles a message longer than one block', () {
      final long = 'a' * 1000;
      final digest = GraphqlPersistedQuery.sha256Hex(long);
      expect(digest, hasLength(64));
      expect(digest, isNot(GraphqlPersistedQuery.sha256Hex('a' * 999)));
    });
  });
}
