import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../features/integrations/data/integration_settings.dart';
import '../cloud_endpoints.dart';
import '../secret_store.dart';
import 'android_oauth_session.dart';
import 'oauth_config.dart';
import 'pkce_loopback_oauth_session.dart';

export 'oauth_scopes.dart';

enum OAuthProviderId { google, microsoft }

class OAuthAccount {
  const OAuthAccount({
    required this.provider,
    required this.email,
    this.displayName,
    this.grantedScopes = const {},
  });

  final OAuthProviderId provider;
  final String email;
  final String? displayName;
  final Set<String> grantedScopes;
}

class OAuthException implements Exception {
  const OAuthException(
    this.message, {
    this.needsReauth = false,
    this.cancelled = false,
  });

  final String message;
  final bool needsReauth;
  final bool cancelled;

  @override
  String toString() => 'OAuthException: $message';
}

/// Thrown when background/non-interactive token refresh cannot proceed without
/// user interaction.
class OAuthSilentRefreshFailedException extends OAuthException {
  const OAuthSilentRefreshFailedException([
    super.message = '인증이 만료되었습니다. 설정에서 다시 연결해 주세요.',
  ]) : super(needsReauth: true);
}

abstract interface class OAuthSession {
  Future<OAuthAccount?> currentAccount();
  Future<OAuthAccount> signIn({required Set<String> scopes});
  Future<String> accessToken({
    required Set<String> scopes,
    bool forceRefresh = false,
    bool interactive = false,
  });
  Future<void> signOut();
  Stream<OAuthAccount?> get accountChanges;
}

/// Default placeholder [OAuthSession] until `auth` wires the real implementation.
class NotConfiguredOAuthSession implements OAuthSession {
  NotConfiguredOAuthSession(this.provider);

  final OAuthProviderId provider;

  @override
  Stream<OAuthAccount?> get accountChanges => const Stream.empty();

  @override
  Future<OAuthAccount?> currentAccount() async => null;

  @override
  Future<OAuthAccount> signIn({required Set<String> scopes}) async {
    throw OAuthException('${provider.name} OAuth is not configured yet.');
  }

  @override
  Future<String> accessToken({
    required Set<String> scopes,
    bool forceRefresh = false,
    bool interactive = false,
  }) async {
    throw OAuthException(
      '${provider.name} OAuth is not configured yet.',
      needsReauth: true,
    );
  }

  @override
  Future<void> signOut() async {}
}

final googleOAuthSessionProvider = Provider<OAuthSession>((ref) {
  final endpoints = ref.watch(cloudEndpointsProvider);
  final secretStore = ref.watch(secretStoreProvider);
  Future<OAuthClientConfig> loadConfig() async {
    final settings = await ref
        .read(integrationSettingsProvider.notifier)
        .ensureLoaded();
    return OAuthClientConfig.resolve(
      secretStore: secretStore,
      googleDesktopClientIdOverride: settings.googleDesktopClientIdOverride,
      googleServerClientIdOverride: settings.googleServerClientIdOverride,
      msClientIdOverride: settings.msClientIdOverride,
    );
  }

  if (!endpoints.isFake && Platform.isAndroid) {
    return AndroidGoogleOAuthSession(
      secretStore: secretStore,
      configLoader: loadConfig,
    );
  }
  return PkceLoopbackOAuthSession(
    provider: OAuthProviderId.google,
    endpoints: endpoints,
    secretStore: secretStore,
    configLoader: loadConfig,
  );
});

final microsoftOAuthSessionProvider = Provider<OAuthSession>((ref) {
  final endpoints = ref.watch(cloudEndpointsProvider);
  final secretStore = ref.watch(secretStoreProvider);
  Future<OAuthClientConfig> loadConfig() async {
    final settings = await ref
        .read(integrationSettingsProvider.notifier)
        .ensureLoaded();
    return OAuthClientConfig.resolve(
      secretStore: secretStore,
      googleDesktopClientIdOverride: settings.googleDesktopClientIdOverride,
      googleServerClientIdOverride: settings.googleServerClientIdOverride,
      msClientIdOverride: settings.msClientIdOverride,
    );
  }

  if (!endpoints.isFake && Platform.isAndroid) {
    return AndroidMicrosoftOAuthSession(
      endpoints: endpoints,
      secretStore: secretStore,
      configLoader: loadConfig,
    );
  }
  return PkceLoopbackOAuthSession(
    provider: OAuthProviderId.microsoft,
    endpoints: endpoints,
    secretStore: secretStore,
    configLoader: loadConfig,
  );
});
