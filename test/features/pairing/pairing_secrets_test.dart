import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tday/features/pairing/domain/pairing_secrets.dart';
import 'package:tday/features/pairing/presentation/manual_pairing_dialog.dart';
import 'package:tday/features/pairing/presentation/pairing_strings.dart';

void main() {
  group('PairingCodeGate', () {
    PairingCodeGate gate() => PairingCodeGate(
      secrets: PairingSecrets(random: Random(7)),
      codeLength: 6,
    );

    test('a correct code is accepted once and then replaced', () {
      final g = gate();
      final code = g.code;
      expect(code, matches(RegExp(r'^\d{6}$')));
      expect(g.consume(code), isTrue);
      expect(g.code, isNot(code));
      expect(g.consume(code), isFalse);
    });

    test('five wrong guesses replace the code', () {
      final g = gate();
      final code = g.code;
      final wrong = code == '000000' ? '111111' : '000000';
      for (var i = 0; i < PairingCodeGate.maxFailedAttempts; i++) {
        expect(g.consume(wrong), isFalse);
      }
      expect(g.code, isNot(code));
    });
  });

  test('tokens are long, URL-safe and distinct', () {
    final secrets = PairingSecrets(random: Random(3));
    final a = secrets.newAuthToken();
    final b = secrets.newAuthToken();
    expect(a.length, greaterThanOrEqualTo(43));
    expect(a, matches(RegExp(r'^[A-Za-z0-9_-]+$')));
    expect(a, isNot(b));
    expect(PairingSecrets.constantTimeEquals(a, a), isTrue);
    expect(PairingSecrets.constantTimeEquals(a, b), isFalse);
  });

  group('parseManualPairingInput', () {
    test('accepts ip:port plus a 6-digit code', () {
      final r = parseManualPairingInput('192.168.0.12:42817', '123 456');
      expect(r.error, isNull);
      expect(r.payload!.host, '192.168.0.12');
      expect(r.payload!.port, 42817);
      expect(r.payload!.pairingCode, '123456');
    });

    test('uses the default port when none is given', () {
      final r = parseManualPairingInput('10.0.0.3', '654321');
      expect(r.payload!.port, 42817);
    });

    test('rejects public hosts, bad ports and bad codes', () {
      expect(
        parseManualPairingInput('8.8.8.8', '123456').error,
        PairingStrings.errorNotLan,
      );
      expect(
        parseManualPairingInput('192.168.0.2:99999', '123456').error,
        PairingStrings.errorPort,
      );
      expect(
        parseManualPairingInput('192.168.0.2', '12a4').error,
        PairingStrings.errorCode,
      );
      expect(
        parseManualPairingInput('', '123456').error,
        PairingStrings.errorEmptyAddress,
      );
    });
  });

  test('syncedAgo formats relative times', () {
    final now = DateTime.utc(2026, 12, 18, 12);
    expect(PairingStrings.syncedAgo(null, now), PairingStrings.neverSynced);
    expect(PairingStrings.syncedAgo(now, now), '방금 전');
    expect(
      PairingStrings.syncedAgo(now.subtract(const Duration(minutes: 5)), now),
      '5분 전',
    );
    expect(
      PairingStrings.syncedAgo(now.subtract(const Duration(hours: 3)), now),
      '3시간 전',
    );
    expect(
      PairingStrings.syncedAgo(now.subtract(const Duration(days: 2)), now),
      '2일 전',
    );
  });
}
