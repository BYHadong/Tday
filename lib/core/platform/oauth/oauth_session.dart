import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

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

abstract interface class OAuthSession {
  Future<OAuthAccount?> currentAccount();
  Future<OAuthAccount> signIn({required Set<String> scopes});
  Future<String> accessToken({required Set<String> scopes});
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
  Future<String> accessToken({required Set<String> scopes}) async {
    throw OAuthException(
      '${provider.name} OAuth is not configured yet.',
      needsReauth: true,
    );
  }

  @override
  Future<void> signOut() async {}
}

final googleOAuthSessionProvider = Provider<OAuthSession>(
  (ref) => NotConfiguredOAuthSession(OAuthProviderId.google),
);

final microsoftOAuthSessionProvider = Provider<OAuthSession>(
  (ref) => NotConfiguredOAuthSession(OAuthProviderId.microsoft),
);
