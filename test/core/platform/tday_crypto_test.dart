import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/platform/platform.dart';

void main() {
  group('TdayCrypto', () {
    test('encrypts and decrypts bytes with AES-256-GCM + PBKDF2', () {
      final plain = Uint8List.fromList(utf8.encode('Tday secret payload 14,500원'));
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
  });
}
