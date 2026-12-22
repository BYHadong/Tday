import '../secret_store.dart';
import 'oauth_local_defines_stub.dart'
    if (dart.library.io) 'oauth_local_defines_io.dart';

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
    String? localDefinesPath,
  }) async {
    final storedSecret = await secretStore.read(
      SecretKeys.googleDesktopClientSecret,
    );
    final needsLocalFallback =
        localDefinesPath != null ||
        _googleDesktopClientIdEnv.trim().isEmpty ||
        _googleDesktopClientSecretEnv.trim().isEmpty ||
        _googleServerClientIdEnv.trim().isEmpty ||
        _msClientIdEnv.trim().isEmpty;
    final localDefines = needsLocalFallback
        ? await loadLocalDartDefines(explicitPath: localDefinesPath)
        : const <String, String>{};
    return OAuthClientConfig(
      googleDesktopClientId: _pick(
        googleDesktopClientIdOverride,
        _googleDesktopClientIdEnv,
        localDefines['TDAY_GOOGLE_DESKTOP_CLIENT_ID'] ?? '',
      ),
      googleDesktopClientSecret: _pick(
        storedSecret,
        _googleDesktopClientSecretEnv,
        localDefines['TDAY_GOOGLE_DESKTOP_CLIENT_SECRET'] ?? '',
      ),
      googleServerClientId: _pick(
        googleServerClientIdOverride,
        _googleServerClientIdEnv,
        localDefines['TDAY_GOOGLE_SERVER_CLIENT_ID'] ?? '',
      ),
      microsoftClientId: _pick(
        msClientIdOverride,
        _msClientIdEnv,
        localDefines['TDAY_MS_CLIENT_ID'] ?? '',
      ),
    );
  }

  static String _pick(
    String? override,
    String envFallback, [
    String localFallback = '',
  ]) {
    final trimmed = override?.trim() ?? '';
    if (trimmed.isNotEmpty) return trimmed;
    final envTrimmed = envFallback.trim();
    if (envTrimmed.isNotEmpty) return envTrimmed;
    return localFallback.trim();
  }
}
