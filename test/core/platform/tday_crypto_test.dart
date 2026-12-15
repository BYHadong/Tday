import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/platform/platform.dart';

void main() {
  group('TdayCrypto', () {
    test('encrypts and decrypts bytes with AES-256-GCM + PBKDF2', () {
      final plain = Uint8List.fromList(
        utf8.encode('Tday secret payload 14,500원'),
      );
      final encrypted = TdayCrypto.encryptBytes(
        plaintext: plain,
        passphrase: 'correct-horse-battery-staple',
        iterations: 100,
      );

      expect(encrypted.length, greaterThan(plain.length));
      final decrypted = TdayCrypto.decryptBytes(
        ciphertext: encrypted,
        passphrase: 'correct-horse-battery-staple',
        iterations: 100,
      );
      expect(utf8.decode(decrypted), 'Tday secret payload 14,500원');
    });

    test('rejects wrong passphrase or tampered ciphertext', () {
      final encrypted = TdayCrypto.encryptString(
        plaintext: '{"amount": 14500}',
        passphrase: 'right-password',
      );

      expect(
        () => TdayCrypto.decryptString(
          base64Ciphertext: encrypted,
          passphrase: 'wrong-password',
        ),
        throwsA(isA<FormatException>()),
      );

      final raw = base64Decode(encrypted);
      raw[raw.length - 1] ^= 0xff;
      expect(
        () => TdayCrypto.decryptBytes(
          ciphertext: raw,
          passphrase: 'right-password',
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('hashPin and verifyPin use salted PBKDF2-SHA256', () {
      final hash1 = TdayCrypto.hashPin('1234', iterations: 50);
      final hash2 = TdayCrypto.hashPin('1234', iterations: 50);

      expect(hash1, startsWith('pbkdf2_sha256\$50\$'));
      expect(hash1, isNot(equals(hash2)));
      expect(TdayCrypto.verifyPin('1234', hash1), isTrue);
      expect(TdayCrypto.verifyPin('1234', hash2), isTrue);
      expect(TdayCrypto.verifyPin('9999', hash1), isFalse);
      expect(TdayCrypto.verifyPin('', hash1), isFalse);
      expect(TdayCrypto.verifyPin('1234', ''), isFalse);
      expect(TdayCrypto.verifyPin('1234', 'invalid-format'), isFalse);
    });
  });
}
