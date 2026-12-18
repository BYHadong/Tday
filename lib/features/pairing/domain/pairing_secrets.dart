import 'dart:convert';
import 'dart:math';

/// Random secrets for LAN pairing: one-time codes, device tokens, device IDs.
///
/// Uses [Random.secure] by default; tests inject a seeded [Random].
class PairingSecrets {
  PairingSecrets({Random? random}) : _random = random ?? Random.secure();

  final Random _random;

  static const int _tokenBytes = 32;
  static const int _idBytes = 12;

  /// A numeric code of [length] digits, e.g. `482913`.
  String newPairingCode(int length) =>
      List.generate(length, (_) => _random.nextInt(10)).join();

  /// A 256-bit URL-safe token that identifies one paired phone.
  String newAuthToken() => _randomBase64(_tokenBytes);

  /// A stable ID for this install (`dev_...`).
  String newDeviceId() => 'dev_${_randomBase64(_idBytes)}';

  String _randomBase64(int bytes) => base64Url
      .encode(List.generate(bytes, (_) => _random.nextInt(256)))
      .replaceAll('=', '');

  /// Compares two secrets in time independent of where they first differ.
  static bool constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}

/// The hub's current one-time pairing code with brute-force protection.
///
/// A code is used up by one successful pairing, and replaced after
/// [maxFailedAttempts] wrong guesses, so a device on the same Wi-Fi cannot
/// try all codes.
class PairingCodeGate {
  PairingCodeGate({required PairingSecrets secrets, required this.codeLength})
    : _secrets = secrets,
      _code = secrets.newPairingCode(codeLength);

  static const int maxFailedAttempts = 5;

  final PairingSecrets _secrets;
  final int codeLength;
  String _code;
  int _failedAttempts = 0;

  String get code => _code;

  /// Replaces the code and resets the failure counter.
  void rotate() {
    _code = _secrets.newPairingCode(codeLength);
    _failedAttempts = 0;
  }

  /// Checks [attempt]; a match or too many misses rotates the code.
  /// Returns whether [attempt] was correct.
  bool consume(String attempt) {
    if (PairingSecrets.constantTimeEquals(attempt.trim(), _code)) {
      rotate();
      return true;
    }
    _failedAttempts++;
    if (_failedAttempts >= maxFailedAttempts) rotate();
    return false;
  }
}
