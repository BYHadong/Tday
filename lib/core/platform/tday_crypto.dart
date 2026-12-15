import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// Pure-Dart authenticated cipher: **AES-256-GCM** + **PBKDF2-HMAC-SHA256**.
///
/// Format of [encryptBytes]:
/// `[magic(4B: "TDY1") | salt(16B) | nonce(12B) | ciphertext(N B) | tag(16B)]`.
class TdayCrypto {
  TdayCrypto._();

  static const int keyLength = 32;
  static const int saltLength = 16;
  static const int nonceLength = 12;
  static const int tagLength = 16;
  static const int defaultIterations = 10000;
  static final Uint8List _magic = Uint8List.fromList([0x54, 0x44, 0x59, 0x31]);

  static final Random _rng = Random.secure();

  /// Generates [length] cryptographically secure random bytes.
  static Uint8List randomBytes(int length) {
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = _rng.nextInt(256);
    }
    return out;
  }

  /// Derives a 256-bit key using PBKDF2-HMAC-SHA256.
  static Uint8List deriveKey({
    required String passphrase,
    required Uint8List salt,
    int iterations = defaultIterations,
    int dkLen = keyLength,
  }) {
    final passBytes = Uint8List.fromList(utf8.encode(passphrase));
    const hLen = 32;
    final l = (dkLen + hLen - 1) ~/ hLen;
    final out = Uint8List(l * hLen);

    for (var block = 1; block <= l; block++) {
      final blockInput = Uint8List(salt.length + 4)
        ..setAll(0, salt)
        ..[salt.length] = (block >> 24) & 0xff
        ..[salt.length + 1] = (block >> 16) & 0xff
        ..[salt.length + 2] = (block >> 8) & 0xff
        ..[salt.length + 3] = block & 0xff;

      var u = _hmacSha256(passBytes, blockInput);
      final t = Uint8List.fromList(u);
      for (var i = 1; i < iterations; i++) {
        u = _hmacSha256(passBytes, u);
        for (var j = 0; j < hLen; j++) {
          t[j] ^= u[j];
        }
      }
      out.setAll((block - 1) * hLen, t);
    }
    return Uint8List.sublistView(out, 0, dkLen);
  }

  /// Encrypts [plaintext] with a random salt + nonce using AES-256-GCM.
  static Uint8List encryptBytes({
    required Uint8List plaintext,
    required String passphrase,
    Uint8List? aad,
    int iterations = defaultIterations,
  }) {
    final salt = randomBytes(saltLength);
    final key = deriveKey(
      passphrase: passphrase,
      salt: salt,
      iterations: iterations,
    );
    final nonce = randomBytes(nonceLength);
    final sealed = _aesGcmEncrypt(
      key: key,
      nonce: nonce,
      plaintext: plaintext,
      aad: aad ?? Uint8List(0),
    );

    final out = Uint8List(
      _magic.length + saltLength + nonceLength + sealed.length,
    );
    var offset = 0;
    out.setAll(offset, _magic);
    offset += _magic.length;
    out.setAll(offset, salt);
    offset += saltLength;
    out.setAll(offset, nonce);
    offset += nonceLength;
    out.setAll(offset, sealed);
    return out;
  }

  /// Decrypts and authenticates [ciphertext] produced by [encryptBytes].
  /// Throws [FormatException] if magic, length, or GCM tag verification fails.
  static Uint8List decryptBytes({
    required Uint8List ciphertext,
    required String passphrase,
    Uint8List? aad,
    int iterations = defaultIterations,
  }) {
    final minLen = _magic.length + saltLength + nonceLength + tagLength;
    if (ciphertext.length < minLen) {
      throw const FormatException('Encrypted payload too short');
    }
    for (var i = 0; i < _magic.length; i++) {
      if (ciphertext[i] != _magic[i]) {
        throw const FormatException('Invalid Tday encrypted header');
      }
    }
    var offset = _magic.length;
    final salt = Uint8List.sublistView(ciphertext, offset, offset + saltLength);
    offset += saltLength;
    final nonce = Uint8List.sublistView(
      ciphertext,
      offset,
      offset + nonceLength,
    );
    offset += nonceLength;
    final sealed = Uint8List.sublistView(ciphertext, offset);

    final key = deriveKey(
      passphrase: passphrase,
      salt: salt,
      iterations: iterations,
    );
    return _aesGcmDecrypt(
      key: key,
      nonce: nonce,
      sealed: sealed,
      aad: aad ?? Uint8List(0),
    );
  }

  /// Convenience UTF-8 string encryption returning base64.
  static String encryptString({
    required String plaintext,
    required String passphrase,
  }) {
    final bytes = encryptBytes(
      plaintext: Uint8List.fromList(utf8.encode(plaintext)),
      passphrase: passphrase,
    );
    return base64Encode(bytes);
  }

  /// Convenience UTF-8 string decryption from base64.
  static String decryptString({
    required String base64Ciphertext,
    required String passphrase,
  }) {
    final bytes = base64Decode(base64Ciphertext);
    final plain = decryptBytes(ciphertext: bytes, passphrase: passphrase);
    return utf8.decode(plain);
  }

  /// Hashes a user PIN using salted PBKDF2-HMAC-SHA256.
  ///
  /// Format: `pbkdf2_sha256$<iterations>$<base64Salt>$<base64DerivedKey>`.
  static String hashPin(String pin, {int iterations = defaultIterations}) {
    final salt = randomBytes(saltLength);
    final dk = deriveKey(passphrase: pin, salt: salt, iterations: iterations);
    return 'pbkdf2_sha256\$$iterations\$${base64Encode(salt)}\$${base64Encode(dk)}';
  }

  /// Verifies [inputPin] against a [storedHash] produced by [hashPin].
  static bool verifyPin(String inputPin, String storedHash) {
    if (inputPin.isEmpty || storedHash.isEmpty) {
      return false;
    }
    final parts = storedHash.split('\$');
    if (parts.length != 4 || parts[0] != 'pbkdf2_sha256') {
      return false;
    }
    final iterations = int.tryParse(parts[1]);
    if (iterations == null || iterations <= 0) {
      return false;
    }
    final Uint8List salt;
    final Uint8List expectedDk;
    try {
      salt = base64Decode(parts[2]);
      expectedDk = base64Decode(parts[3]);
    } on FormatException {
      return false;
    }
    if (salt.isEmpty || expectedDk.isEmpty) {
      return false;
    }
    final actualDk = deriveKey(
      passphrase: inputPin,
      salt: salt,
      iterations: iterations,
      dkLen: expectedDk.length,
    );
    var diff = 0;
    for (var i = 0; i < expectedDk.length; i++) {
      diff |= actualDk[i] ^ expectedDk[i];
    }
    return diff == 0;
  }

  // ---------------------------------------------------------------------------
  // AES-256-GCM (NIST SP 800-38D)
  // ---------------------------------------------------------------------------

  static Uint8List _aesGcmEncrypt({
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List plaintext,
    required Uint8List aad,
  }) {
    final roundKeys = _expandAes256Key(key);
    final h = _aesEncryptBlock(Uint8List(16), roundKeys);

    final j0 = Uint8List(16)
      ..setAll(0, nonce)
      ..[15] = 1;

    final ciphertext = _gctr(roundKeys, _inc32(j0), plaintext);
    final s = _ghash(h, aad, ciphertext);
    final tag = _gctr(roundKeys, j0, s);

    final out = Uint8List(ciphertext.length + tagLength);
    out.setAll(0, ciphertext);
    out.setAll(ciphertext.length, tag);
    return out;
  }

  static Uint8List _aesGcmDecrypt({
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List sealed,
    required Uint8List aad,
  }) {
    if (sealed.length < tagLength) {
      throw const FormatException('Missing GCM authentication tag');
    }
    final ctLen = sealed.length - tagLength;
    final ciphertext = Uint8List.sublistView(sealed, 0, ctLen);
    final tag = Uint8List.sublistView(sealed, ctLen);

    final roundKeys = _expandAes256Key(key);
    final h = _aesEncryptBlock(Uint8List(16), roundKeys);

    final j0 = Uint8List(16)
      ..setAll(0, nonce)
      ..[15] = 1;

    final s = _ghash(h, aad, ciphertext);
    final expectedTag = _gctr(roundKeys, j0, s);

    var diff = 0;
    for (var i = 0; i < tagLength; i++) {
      diff |= tag[i] ^ expectedTag[i];
    }
    if (diff != 0) {
      throw const FormatException('AES-GCM authentication tag mismatch');
    }

    return _gctr(roundKeys, _inc32(j0), ciphertext);
  }

  static Uint8List _inc32(Uint8List block) {
    final out = Uint8List.fromList(block);
    var ctr = (out[12] << 24) | (out[13] << 16) | (out[14] << 8) | out[15];
    ctr = (ctr + 1) & 0xffffffff;
    out[12] = (ctr >> 24) & 0xff;
    out[13] = (ctr >> 16) & 0xff;
    out[14] = (ctr >> 8) & 0xff;
    out[15] = ctr & 0xff;
    return out;
  }

  static Uint8List _gctr(Uint32List roundKeys, Uint8List icb, Uint8List input) {
    if (input.isEmpty) return Uint8List(0);
    final out = Uint8List(input.length);
    var cb = Uint8List.fromList(icb);
    for (var offset = 0; offset < input.length; offset += 16) {
      final keystream = _aesEncryptBlock(cb, roundKeys);
      final remaining = input.length - offset;
      final blockLen = remaining < 16 ? remaining : 16;
      for (var i = 0; i < blockLen; i++) {
        out[offset + i] = input[offset + i] ^ keystream[i];
      }
      cb = _inc32(cb);
    }
    return out;
  }

  static Uint8List _ghash(Uint8List h, Uint8List aad, Uint8List ciphertext) {
    final y = Uint8List(16);
    void processBlocks(Uint8List data) {
      for (var offset = 0; offset < data.length; offset += 16) {
        final end = offset + 16 <= data.length ? offset + 16 : data.length;
        for (var i = 0; i < end - offset; i++) {
          y[i] ^= data[offset + i];
        }
        _gf128Mul(y, h);
      }
    }

    processBlocks(aad);
    processBlocks(ciphertext);

    final lenBlock = Uint8List(16);
    final aadBits = aad.length * 8;
    final ctBits = ciphertext.length * 8;
    for (var i = 0; i < 8; i++) {
      lenBlock[7 - i] = (aadBits >> (i * 8)) & 0xff;
      lenBlock[15 - i] = (ctBits >> (i * 8)) & 0xff;
    }
    for (var i = 0; i < 16; i++) {
      y[i] ^= lenBlock[i];
    }
    _gf128Mul(y, h);
    return y;
  }

  static void _gf128Mul(Uint8List x, Uint8List h) {
    final z = Uint8List(16);
    final v = Uint8List.fromList(h);
    for (var i = 0; i < 16; i++) {
      final xi = x[i];
      for (var bit = 7; bit >= 0; bit--) {
        if (((xi >> bit) & 1) != 0) {
          for (var j = 0; j < 16; j++) {
            z[j] ^= v[j];
          }
        }
        final lsb = v[15] & 1;
        for (var j = 15; j > 0; j--) {
          v[j] = ((v[j] >> 1) | ((v[j - 1] & 1) << 7)) & 0xff;
        }
        v[0] = (v[0] >> 1) & 0xff;
        if (lsb != 0) {
          v[0] ^= 0xe1;
        }
      }
    }
    x.setAll(0, z);
  }

  // ---------------------------------------------------------------------------
  // AES-256 block cipher (FIPS 197)
  // ---------------------------------------------------------------------------

  static Uint32List _expandAes256Key(Uint8List key) {
    const nk = 8;
    const nr = 14;
    final w = Uint32List(4 * (nr + 1));
    for (var i = 0; i < nk; i++) {
      w[i] =
          (key[4 * i] << 24) |
          (key[4 * i + 1] << 16) |
          (key[4 * i + 2] << 8) |
          key[4 * i + 3];
    }
    for (var i = nk; i < w.length; i++) {
      var temp = w[i - 1];
      if (i % nk == 0) {
        temp = _subWord(_rotWord(temp)) ^ (_rcon[i ~/ nk] << 24);
      } else if (i % nk == 4) {
        temp = _subWord(temp);
      }
      w[i] = w[i - nk] ^ temp;
    }
    return w;
  }

  static int _rotWord(int w) => ((w << 8) | (w >>> 24)) & 0xffffffff;

  static int _subWord(int w) =>
      (_sbox[(w >>> 24) & 0xff] << 24) |
      (_sbox[(w >>> 16) & 0xff] << 16) |
      (_sbox[(w >>> 8) & 0xff] << 8) |
      _sbox[w & 0xff];

  static Uint8List _aesEncryptBlock(Uint8List input, Uint32List w) {
    final s = Uint8List.fromList(input);
    _addRoundKey(s, w, 0);
    for (var round = 1; round < 14; round++) {
      for (var i = 0; i < 16; i++) {
        s[i] = _sbox[s[i]];
      }
      _shiftRows(s);
      _mixColumns(s);
      _addRoundKey(s, w, round);
    }
    for (var i = 0; i < 16; i++) {
      s[i] = _sbox[s[i]];
    }
    _shiftRows(s);
    _addRoundKey(s, w, 14);
    return s;
  }

  static void _addRoundKey(Uint8List s, Uint32List w, int round) {
    final base = round * 4;
    for (var c = 0; c < 4; c++) {
      final rk = w[base + c];
      s[4 * c] ^= (rk >>> 24) & 0xff;
      s[4 * c + 1] ^= (rk >>> 16) & 0xff;
      s[4 * c + 2] ^= (rk >>> 8) & 0xff;
      s[4 * c + 3] ^= rk & 0xff;
    }
  }

  static void _shiftRows(Uint8List s) {
    final t1 = s[1];
    s[1] = s[5];
    s[5] = s[9];
    s[9] = s[13];
    s[13] = t1;

    final t2 = s[2];
    final t6 = s[6];
    s[2] = s[10];
    s[6] = s[14];
    s[10] = t2;
    s[14] = t6;

    final t15 = s[15];
    s[15] = s[11];
    s[11] = s[7];
    s[7] = s[3];
    s[3] = t15;
  }

  static int _xtime(int a) => ((a << 1) ^ ((a & 0x80) != 0 ? 0x1b : 0)) & 0xff;

  static void _mixColumns(Uint8List s) {
    for (var c = 0; c < 4; c++) {
      final i = c * 4;
      final a0 = s[i];
      final a1 = s[i + 1];
      final a2 = s[i + 2];
      final a3 = s[i + 3];
      final t = a0 ^ a1 ^ a2 ^ a3;
      s[i] ^= t ^ _xtime(a0 ^ a1);
      s[i + 1] ^= t ^ _xtime(a1 ^ a2);
      s[i + 2] ^= t ^ _xtime(a2 ^ a3);
      s[i + 3] ^= t ^ _xtime(a3 ^ a0);
    }
  }

  // ---------------------------------------------------------------------------
  // HMAC-SHA256 & SHA-256 (FIPS 180-4)
  // ---------------------------------------------------------------------------

  static Uint8List _hmacSha256(Uint8List key, Uint8List data) {
    const blockSize = 64;
    final k = key.length > blockSize ? _sha256(key) : key;
    final paddedKey = Uint8List(blockSize)..setAll(0, k);
    final ipad = Uint8List(blockSize);
    final opad = Uint8List(blockSize);
    for (var i = 0; i < blockSize; i++) {
      ipad[i] = paddedKey[i] ^ 0x36;
      opad[i] = paddedKey[i] ^ 0x5c;
    }
    final inner = Uint8List(blockSize + data.length)
      ..setAll(0, ipad)
      ..setAll(blockSize, data);
    final innerHash = _sha256(inner);
    final outer = Uint8List(blockSize + innerHash.length)
      ..setAll(0, opad)
      ..setAll(blockSize, innerHash);
    return _sha256(outer);
  }

  static Uint8List _sha256(Uint8List data) {
    final bitLen = data.length * 8;
    final padLen = ((56 - (data.length + 1) % 64) + 64) % 64;
    final padded = Uint8List(data.length + 1 + padLen + 8)
      ..setAll(0, data)
      ..[data.length] = 0x80;
    final bd = ByteData.sublistView(padded);
    bd.setUint64(padded.length - 8, bitLen, Endian.big);

    final h = Uint32List.fromList(_sha256Init);
    final w = Uint32List(64);

    for (var offset = 0; offset < padded.length; offset += 64) {
      for (var i = 0; i < 16; i++) {
        w[i] = bd.getUint32(offset + i * 4, Endian.big);
      }
      for (var i = 16; i < 64; i++) {
        final s0 =
            _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 =
            _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }

      var a = h[0], b = h[1], c = h[2], d = h[3];
      var e = h[4], f = h[5], g = h[6], hh = h[7];

      for (var i = 0; i < 64; i++) {
        final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
        final ch = (e & f) ^ ((~e) & g);
        final temp1 = (hh + s1 + ch + _sha256K[i] + w[i]) & 0xffffffff;
        final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xffffffff;

        hh = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xffffffff;
      }

      h[0] = (h[0] + a) & 0xffffffff;
      h[1] = (h[1] + b) & 0xffffffff;
      h[2] = (h[2] + c) & 0xffffffff;
      h[3] = (h[3] + d) & 0xffffffff;
      h[4] = (h[4] + e) & 0xffffffff;
      h[5] = (h[5] + f) & 0xffffffff;
      h[6] = (h[6] + g) & 0xffffffff;
      h[7] = (h[7] + hh) & 0xffffffff;
    }

    final out = Uint8List(32);
    final outBd = ByteData.sublistView(out);
    for (var i = 0; i < 8; i++) {
      outBd.setUint32(i * 4, h[i], Endian.big);
    }
    return out;
  }

  static int _rotr(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xffffffff;

  static const List<int> _rcon = [
    0x00,
    0x01,
    0x02,
    0x04,
    0x08,
    0x10,
    0x20,
    0x40,
  ];

  static const List<int> _sbox = [
    0x63,
    0x7c,
    0x77,
    0x7b,
    0xf2,
    0x6b,
    0x6f,
    0xc5,
    0x30,
    0x01,
    0x67,
    0x2b,
    0xfe,
    0xd7,
    0xab,
    0x76,
    0xca,
    0x82,
    0xc9,
    0x7d,
    0xfa,
    0x59,
    0x47,
    0xf0,
    0xad,
    0xd4,
    0xa2,
    0xaf,
    0x9c,
    0xa4,
    0x72,
    0xc0,
    0xb7,
    0xfd,
    0x93,
    0x26,
    0x36,
    0x3f,
    0xf7,
    0xcc,
    0x34,
    0xa5,
    0xe5,
    0xf1,
    0x71,
    0xd8,
    0x31,
    0x15,
    0x04,
    0xc7,
    0x23,
    0xc3,
    0x18,
    0x96,
    0x05,
    0x9a,
    0x07,
    0x12,
    0x80,
    0xe2,
    0xeb,
    0x27,
    0xb2,
    0x75,
    0x09,
    0x83,
    0x2c,
    0x1a,
    0x1b,
    0x6e,
    0x5a,
    0xa0,
    0x52,
    0x3b,
    0xd6,
    0xb3,
    0x29,
    0xe3,
    0x2f,
    0x84,
    0x53,
    0xd1,
    0x00,
    0xed,
    0x20,
    0xfc,
    0xb1,
    0x5b,
    0x6a,
    0xcb,
    0xbe,
    0x39,
    0x4a,
    0x4c,
    0x58,
    0xcf,
    0xd0,
    0xef,
    0xaa,
    0xfb,
    0x43,
    0x4d,
    0x33,
    0x85,
    0x45,
    0xf9,
    0x02,
    0x7f,
    0x50,
    0x3c,
    0x9f,
    0xa8,
    0x51,
    0xa3,
    0x40,
    0x8f,
    0x92,
    0x9d,
    0x38,
    0xf5,
    0xbc,
    0xb6,
    0xda,
    0x21,
    0x10,
    0xff,
    0xf3,
    0xd2,
    0xcd,
    0x0c,
    0x13,
    0xec,
    0x5f,
    0x97,
    0x44,
    0x17,
    0xc4,
    0xa7,
    0x7e,
    0x3d,
    0x64,
    0x5d,
    0x19,
    0x73,
    0x60,
    0x81,
    0x4f,
    0xdc,
    0x22,
    0x2a,
    0x90,
    0x88,
    0x46,
    0xee,
    0xb8,
    0x14,
    0xde,
    0x5e,
    0x0b,
    0xdb,
    0xe0,
    0x32,
    0x3a,
    0x0a,
    0x49,
    0x06,
    0x24,
    0x5c,
    0xc2,
    0xd3,
    0xac,
    0x62,
    0x91,
    0x95,
    0xe4,
    0x79,
    0xe7,
    0xc8,
    0x37,
    0x6d,
    0x8d,
    0xd5,
    0x4e,
    0xa9,
    0x6c,
    0x56,
    0xf4,
    0xea,
    0x65,
    0x7a,
    0xae,
    0x08,
    0xba,
    0x78,
    0x25,
    0x2e,
    0x1c,
    0xa6,
    0xb4,
    0xc6,
    0xe8,
    0xdd,
    0x74,
    0x1f,
    0x4b,
    0xbd,
    0x8b,
    0x8a,
    0x70,
    0x3e,
    0xb5,
    0x66,
    0x48,
    0x03,
    0xf6,
    0x0e,
    0x61,
    0x35,
    0x57,
    0xb9,
    0x86,
    0xc1,
    0x1d,
    0x9e,
    0xe1,
    0xf8,
    0x98,
    0x11,
    0x69,
    0xd9,
    0x8e,
    0x94,
    0x9b,
    0x1e,
    0x87,
    0xe9,
    0xce,
    0x55,
    0x28,
    0xdf,
    0x8c,
    0xa1,
    0x89,
    0x0d,
    0xbf,
    0xe6,
    0x42,
    0x68,
    0x41,
    0x99,
    0x2d,
    0x0f,
    0xb0,
    0x54,
    0xbb,
    0x16,
  ];

  static const List<int> _sha256Init = [
    0x6a09e667,
    0xbb67ae85,
    0x3c6ef372,
    0xa54ff53a,
    0x510e527f,
    0x9b05688c,
    0x1f83d9ab,
    0x5be0cd19,
  ];

  static const List<int> _sha256K = [
    0x428a2f98,
    0x71374491,
    0xb5c0fbcf,
    0xe9b5dba5,
    0x3956c25b,
    0x59f111f1,
    0x923f82a4,
    0xab1c5ed5,
    0xd807aa98,
    0x12835b01,
    0x243185be,
    0x550c7dc3,
    0x72be5d74,
    0x80deb1fe,
    0x9bdc06a7,
    0xc19bf174,
    0xe49b69c1,
    0xefbe4786,
    0x0fc19dc6,
    0x240ca1cc,
    0x2de92c6f,
    0x4a7484aa,
    0x5cb0a9dc,
    0x76f988da,
    0x983e5152,
    0xa831c66d,
    0xb00327c8,
    0xbf597fc7,
    0xc6e00bf3,
    0xd5a79147,
    0x06ca6351,
    0x14292967,
    0x27b70a85,
    0x2e1b2138,
    0x4d2c6dfc,
    0x53380d13,
    0x650a7354,
    0x766a0abb,
    0x81c2c92e,
    0x92722c85,
    0xa2bfe8a1,
    0xa81a664b,
    0xc24b8b70,
    0xc76c51a3,
    0xd192e819,
    0xd6990624,
    0xf40e3585,
    0x106aa070,
    0x19a4c116,
    0x1e376c08,
    0x2748774c,
    0x34b0bcb5,
    0x391c0cb3,
    0x4ed8aa4a,
    0x5b9cca4f,
    0x682e6ff3,
    0x748f82ee,
    0x78a5636f,
    0x84c87814,
    0x8cc70208,
    0x90befffa,
    0xa4506ceb,
    0xbef9a3f7,
    0xc67178f2,
  ];
}
