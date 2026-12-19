import '../secret_store.dart';

const String _googleDesktopClientIdEnv = String.fromEnvironment(
  'TDAY_GOOGLE_DESKTOP_CLIENT_ID',
);
const String _googleDesktopClientSecretEnv = String.fromEnvironment(
  'TDAY_GOOGLE_DESKTOP_CLIENT_SECRET',
);
const String _googleServerClientIdEnv = String.fromEnvironment(
  'TDAY_GOOGLE_SERVER_CLIENT_ID',
);
const String _msClientIdEnv = String.fromEnvironment('TDAY_MS_CLIENT_ID');

/// Runtime OAuth client configuration resolved from `--dart-define`,
/// [IntegrationSettings] overrides, and [SecretStore].
class OAuthClientConfig {
  const OAuthClientConfig({
    this.googleDesktopClientId = '',
    this.googleDesktopClientSecret = '',
    this.googleServerClientId = '',
    this.microsoftClientId = '',
  });

  final String googleDesktopClientId;
  final String googleDesktopClientSecret;
  final String googleServerClientId;
  final String microsoftClientId;

  static Future<OAuthClientConfig> resolve({
    required SecretStore secretStore,
    String? googleDesktopClientIdOverride,
    String? googleServerClientIdOverride,
    String? msClientIdOverride,
  }) async {
    final storedSecret = await secretStore.read(
      SecretKeys.googleDesktopClientSecret,
    );
    return OAuthClientConfig(
      googleDesktopClientId: _pick(
        googleDesktopClientIdOverride,
        _googleDesktopClientIdEnv,
      ),
      googleDesktopClientSecret: _pick(
        storedSecret,
        _googleDesktopClientSecretEnv,
      ),
      googleServerClientId: _pick(
        googleServerClientIdOverride,
        _googleServerClientIdEnv,
      ),
      microsoftClientId: _pick(msClientIdOverride, _msClientIdEnv),
    );
  }

  static String _pick(String? override, String fallback) {
    final trimmed = override?.trim() ?? '';
    return trimmed.isNotEmpty ? trimmed : fallback.trim();
  }
}
