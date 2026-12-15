import 'dart:convert';

/// SHA-256 for Automatic Persisted Queries.
///
/// APQ identifies a document by the hex SHA-256 of its text, and the runtime
/// dependency floor of this package is `zuraffa_core`, `zorphy_annotation`,
/// `http`, a WebSocket transport and `meta` - no crypto package - so the
/// digest is computed here. It is an identifier, not a security boundary, but
/// it is still the real algorithm: the known-answer vectors in the test suite
/// pin it against FIPS 180-4.
abstract final class GraphqlPersistedQuery {
  /// The lowercase hex SHA-256 of [document]'s UTF-8 bytes.
  static String sha256Hex(String document) =>
      _Sha256.digest(utf8.encode(document));
}

final class _Sha256 {
  static const List<int> _roundConstants = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, //
    0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc,
    0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
    0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3,
    0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5,
    0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  static const List<int> _initialState = <int>[
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, //
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  ];

  static const int _mask = 0xffffffff;

  /// The lowercase hex SHA-256 of [message].
  static String digest(List<int> message) {
    final padded = <int>[...message, 0x80];
    while (padded.length % 64 != 56) {
      padded.add(0);
    }
    final bitLength = message.length * 8;
    for (var shift = 56; shift >= 0; shift -= 8) {
      padded.add((bitLength >> shift) & 0xff);
    }

    final state = List<int>.of(_initialState);
    final schedule = List<int>.filled(64, 0);
    for (var offset = 0; offset < padded.length; offset += 64) {
      for (var index = 0; index < 16; index++) {
        final at = offset + index * 4;
        schedule[index] =
            (padded[at] << 24) |
            (padded[at + 1] << 16) |
            (padded[at + 2] << 8) |
            padded[at + 3];
      }
      for (var index = 16; index < 64; index++) {
        final w15 = schedule[index - 15];
        final w2 = schedule[index - 2];
        final s0 = _rotr(w15, 7) ^ _rotr(w15, 18) ^ (w15 >> 3);
        final s1 = _rotr(w2, 17) ^ _rotr(w2, 19) ^ (w2 >> 10);
        schedule[index] =
            (schedule[index - 16] + s0 + schedule[index - 7] + s1) & _mask;
      }

      var a = state[0];
      var b = state[1];
      var c = state[2];
      var d = state[3];
      var e = state[4];
      var f = state[5];
      var g = state[6];
      var h = state[7];

      for (var index = 0; index < 64; index++) {
        final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
        final choice = (e & f) ^ ((~e) & g);
        final temp1 =
            (h + s1 + choice + _roundConstants[index] + schedule[index]) &
            _mask;
        final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
        final majority = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + majority) & _mask;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & _mask;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & _mask;
      }

      state[0] = (state[0] + a) & _mask;
      state[1] = (state[1] + b) & _mask;
      state[2] = (state[2] + c) & _mask;
      state[3] = (state[3] + d) & _mask;
      state[4] = (state[4] + e) & _mask;
      state[5] = (state[5] + f) & _mask;
      state[6] = (state[6] + g) & _mask;
      state[7] = (state[7] + h) & _mask;
    }

    final buffer = StringBuffer();
    for (final word in state) {
      buffer.write(word.toRadixString(16).padLeft(8, '0'));
    }
    return buffer.toString();
  }

  static int _rotr(int value, int bits) =>
      ((value >> bits) | (value << (32 - bits))) & _mask;
}
