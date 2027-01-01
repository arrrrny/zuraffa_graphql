import 'package:test/test.dart';
import 'package:zuraffa_graphql/src/wire/graphql_wire_decoding.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

/// Paired unit tests for `decodeErrorEntry` / `normalizeInboundResponse` in
/// `lib/src/wire/graphql_wire_decoding.dart`.
///
/// These cover the salvage from the `fix/issue-69` branch: a rejected error
/// entry that carries an `extensions` map keeps that map (and a string
/// `message`) even when a sibling field is mistyped, so the failure mapper
/// and the auth interceptor still see `code`. An entry with no `extensions`
/// map keeps the existing placeholder behaviour.
void main() {
  group('decodeErrorEntry salvage', () {
    test('keeps a string message and an extensions map when a sibling '
        'field (path) is mistyped', () {
      final error = decodeErrorEntry(<String, Object?>{
        'message': 'jwt expired',
        'path': 'user',
        'extensions': <String, Object?>{'code': 'UNAUTHENTICATED'},
      });
      expect(error.message, 'jwt expired');
      expect(error.code, 'UNAUTHENTICATED');
      // the mistyped `path` is dropped, not carried
      expect(error.path, isEmpty);
      expect(error.extensions['code'], 'UNAUTHENTICATED');
    });

    test('keeps extensions.code when the message itself is mistyped', () {
      final error = decodeErrorEntry(<String, Object?>{
        'message': 42,
        'extensions': <String, Object?>{'code': 'X'},
      });
      expect(error.message, contains('Malformed GraphQL error'));
      expect(error.code, 'X');
      expect(error.extensions['code'], 'X');
    });

    test('keeps a full extensions map (with or without a code) when a '
        'sibling field is mistyped', () {
      final withCode = decodeErrorEntry(<String, Object?>{
        'message': 'bad',
        'path': <Object?>[1, 2, 'oops'],
        'extensions': <String, Object?>{'code': 'BAD_USER_INPUT'},
      });
      expect(withCode.message, 'bad');
      expect(withCode.code, 'BAD_USER_INPUT');

      final withoutCode = decodeErrorEntry(<String, Object?>{
        'message': 'bad',
        'path': 'oops',
        'extensions': <String, Object?>{'custom': 1},
      });
      expect(withoutCode.message, 'bad');
      expect(withoutCode.code, isNull);
      expect(withoutCode.extensions['custom'], 1);
    });

    test('an entry with no extensions map keeps the placeholder (no '
        'salvage)', () {
      final error = decodeErrorEntry(<String, Object?>{
        'message': 'bad',
        'locations': 'oops',
      });
      expect(error.message, contains('Malformed GraphQL error'));
      expect(error.code, isNull);
      expect(error.extensions, isEmpty);
    });

    test('a non-map entry stays a placeholder', () {
      final error = decodeErrorEntry('not-a-map');
      expect(error.message, contains('Malformed GraphQL error'));
      expect(error.code, isNull);
      expect(error.extensions, isEmpty);
    });
  });

  group('normalizeInboundResponse', () {
    test('normalizes a mixed errors list, keeps siblings and data, and does '
        'not drop the salvageable entry', () {
      final wire = <String, Object?>{
        'data': <String, Object?>{'x': 1},
        'errors': <Object?>[
          <String, Object?>{'message': 'ok'},
          <String, Object?>{'message': 'bad', 'locations': 'oops'},
          <String, Object?>{
            'message': 'jwt expired',
            'path': 'user',
            'extensions': <String, Object?>{'code': 'UNAUTHENTICATED'},
          },
        ],
      };
      final normalized = normalizeInboundResponse(wire);
      expect(normalized['data'], <String, Object?>{'x': 1});
      final errors = (normalized['errors']! as List)
          .map(
            (e) =>
                GraphqlError.fromWire(e as Map<String, Object?>).getOrThrow(),
          )
          .toList();
      expect(errors, hasLength(3));
      expect(errors[0].message, 'ok');
      expect(errors[1].message, contains('Malformed GraphQL error'));
      expect(errors[2].message, 'jwt expired');
      expect(errors[2].code, 'UNAUTHENTICATED');
      expect(errors[2].path, isEmpty);
    });
  });
}
