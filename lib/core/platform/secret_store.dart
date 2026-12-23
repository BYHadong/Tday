import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'app_profile.dart';

/// Encrypted key-value store for sensitive credentials (API keys, OAuth tokens,
/// backup passphrases, desktop client secrets).
///
/// Values stored here must NEVER be serialized into `TdayStore.toJson()`,
/// logged, or included in LAN sync or backups.
abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  Future<void> deleteAll();
}

/// Well-known secret key builders.
abstract final class SecretKeys {
  static String llmApiKey(String provider) => 'llm_api_key_$provider';
  static String oauthTokens(String provider) => 'oauth_tokens_$provider';
  static const String cloudBackupPassphrase = 'cloud_backup_passphrase';
  static const String googleDesktopClientSecret =
      'google_desktop_client_secret';
  static const String pcAudioVaultKey = 'pc_audio_vault_key';
}

/// [SecretStore] backed by `flutter_secure_storage`, isolated by profile.
class FlutterSecureSecretStore implements SecretStore {
  FlutterSecureSecretStore({
    FlutterSecureStorage? storage,
    String profile = tdayProfileEnv,
  }) : _storage = storage ?? const FlutterSecureStorage(),
       _prefix = _buildPrefix(profile);

  final FlutterSecureStorage _storage;
  final String _prefix;

  static String _buildPrefix(String profile) {
    final sanitized = sanitizeProfileName(profile);
    return sanitized.isEmpty ? 'tday_' : 'tday_${sanitized}_';
  }

  String _scoped(String key) => '$_prefix$key';

  @override
  Future<String?> read(String key) => _storage.read(key: _scoped(key));

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: _scoped(key), value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: _scoped(key));

  @override
  Future<void> deleteAll() async {
    final all = await _storage.readAll();
    for (final key in all.keys) {
      if (key.startsWith(_prefix)) {
        await _storage.delete(key: key);
      }
    }
  }
}

/// In-memory [SecretStore] for deterministic unit and widget tests.
class InMemorySecretStore implements SecretStore {
  final Map<String, String> _store = {};

  @override
  Future<String?> read(String key) async => _store[key];

  @override
  Future<void> write(String key, String value) async {
    _store[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _store.remove(key);
  }

  @override
  Future<void> deleteAll() async {
    _store.clear();
  }
}

final secretStoreProvider = Provider<SecretStore>((ref) {
  if (Platform.environment.containsKey('FLUTTER_TEST')) {
    return InMemorySecretStore();
  }
  final profile = ref.watch(tdayProfileProvider);
  return FlutterSecureSecretStore(profile: profile);
});
