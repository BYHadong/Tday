import 'dart:convert';

import 'oauth_session.dart';

/// Persisted OAuth token bundle stored in [SecretStore].
class OAuthTokenSet {
  const OAuthTokenSet({
    required this.provider,
    required this.accessToken,
    required this.expiresAtUtc,
    required this.email,
    this.refreshToken,
    this.displayName,
    this.grantedScopes = const {},
  });

  final OAuthProviderId provider;
  final String accessToken;
  final String? refreshToken;
  final DateTime expiresAtUtc;
  final String email;
  final String? displayName;
  final Set<String> grantedScopes;

  bool get isExpiredOrExpiringSoon => DateTime.now().toUtc().isAfter(
    expiresAtUtc.subtract(const Duration(seconds: 60)),
  );

  OAuthAccount toAccount() => OAuthAccount(
    provider: provider,
    email: email,
    displayName: displayName,
    grantedScopes: grantedScopes,
  );

  OAuthTokenSet copyWith({
    String? accessToken,
    String? refreshToken,
    DateTime? expiresAtUtc,
    String? email,
    String? displayName,
    Set<String>? grantedScopes,
  }) {
    return OAuthTokenSet(
      provider: provider,
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      expiresAtUtc: expiresAtUtc ?? this.expiresAtUtc,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      grantedScopes: grantedScopes ?? this.grantedScopes,
    );
  }

  Map<String, dynamic> toJson() => {
    'provider': provider.name,
    'accessToken': accessToken,
    if (refreshToken != null) 'refreshToken': refreshToken,
    'expiresAtUtc': expiresAtUtc.toUtc().toIso8601String(),
    'email': email,
    if (displayName != null) 'displayName': displayName,
    'grantedScopes': grantedScopes.toList(),
  };

  static OAuthTokenSet? tryParse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return null;
      final providerName = map['provider'] as String?;
      final provider = OAuthProviderId.values.firstWhere(
        (p) => p.name == providerName,
        orElse: () => OAuthProviderId.google,
      );
      final accessToken = map['accessToken'] as String?;
      final expiresRaw = map['expiresAtUtc'] as String?;
      final email = map['email'] as String?;
      if (accessToken == null || expiresRaw == null || email == null) {
        return null;
      }
      final expiresAt = DateTime.tryParse(expiresRaw)?.toUtc();
      if (expiresAt == null) return null;
      final scopesRaw = map['grantedScopes'];
      final scopes = scopesRaw is List
          ? scopesRaw.whereType<String>().toSet()
          : <String>{};
      return OAuthTokenSet(
        provider: provider,
        accessToken: accessToken,
        refreshToken: map['refreshToken'] as String?,
        expiresAtUtc: expiresAt,
        email: email,
        displayName: map['displayName'] as String?,
        grantedScopes: scopes,
      );
    } catch (_) {
      return null;
    }
  }
}
