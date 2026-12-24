import 'dart:async';

import 'package:tday/core/platform/oauth/oauth_session.dart';

/// Deterministic in-memory [OAuthSession] for unit and widget tests.
class FakeOAuthSession implements OAuthSession {
  FakeOAuthSession({
    required this.provider,
    OAuthAccount? initialAccount,
    String initialToken = 'fake-access-token',
  }) : _account = initialAccount,
       _token = initialToken;

  final OAuthProviderId provider;
  OAuthAccount? _account;
  String _token;
  final _controller = StreamController<OAuthAccount?>.broadcast();

  /// Optional error to throw on [signIn] or [accessToken].
  OAuthException? nextError;

  @override
  Stream<OAuthAccount?> get accountChanges => _controller.stream;

  @override
  Future<OAuthAccount?> currentAccount() async => _account;

  @override
  Future<OAuthAccount> signIn({required Set<String> scopes}) async {
    if (nextError != null) {
      final err = nextError!;
      nextError = null;
      throw err;
    }
    final merged = {...?_account?.grantedScopes, ...scopes};
    _account = OAuthAccount(
      provider: provider,
      email: _account?.email ?? 'tester@example.com',
      displayName: _account?.displayName ?? 'Test User',
      grantedScopes: merged,
    );
    _controller.add(_account);
    return _account!;
  }

  @override
  Future<String> accessToken({
    required Set<String> scopes,
    bool forceRefresh = false,
    bool interactive = false,
  }) async {
    if (nextError != null) {
      final err = nextError!;
      nextError = null;
      throw err;
    }
    if (_account == null) {
      throw const OAuthException('Not signed in', needsReauth: true);
    }
    if (!OAuthScopes.hasAllScopes(_account!.grantedScopes, scopes)) {
      throw const OAuthException(
        '추가 권한이 필요합니다. 계정을 다시 연결해 주세요.',
        needsReauth: true,
      );
    }
    return _token;
  }

  @override
  Future<void> signOut() async {
    _account = null;
    _controller.add(null);
  }

  void setToken(String token) {
    _token = token;
  }

  void dispose() {
    _controller.close();
  }
}
