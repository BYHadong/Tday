import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import '../../logging/structured_file_logger.dart';
import '../cloud_endpoints.dart';
import '../secret_store.dart';
import 'oauth_session.dart';
import 'oauth_tokens.dart';
import 'pkce_loopback_oauth_session.dart';

/// Android Google [OAuthSession] using `google_sign_in` v7 authorization API.
class AndroidGoogleOAuthSession implements OAuthSession {
  AndroidGoogleOAuthSession({
    required this._secretStore,
    required this._configLoader,
  });

  final SecretStore _secretStore;
  final OAuthConfigLoader _configLoader;
  final _accountController = StreamController<OAuthAccount?>.broadcast();
  bool _initialized = false;

  @override
  Stream<OAuthAccount?> get accountChanges => _accountController.stream;

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    final config = await _configLoader();
    if (config.googleServerClientId.isEmpty) {
      throw const OAuthException(
        'Google Server Client ID가 설정되지 않았습니다. '
        'TDAY_GOOGLE_SERVER_CLIENT_ID를 전달하거나 "고급: OAuth 클라이언트 설정"에서 입력해 주세요.',
      );
    }
    await GoogleSignIn.instance.initialize(
      serverClientId: config.googleServerClientId,
    );
    _initialized = true;
  }

  @override
  Future<OAuthAccount?> currentAccount() async {
    final raw = await _secretStore.read(
      SecretKeys.oauthTokens(OAuthProviderId.google.name),
    );
    return OAuthTokenSet.tryParse(raw)?.toAccount();
  }

  @override
  Future<OAuthAccount> signIn({required Set<String> scopes}) async {
    await _ensureInitialized();
    try {
      final existing = OAuthTokenSet.tryParse(
        await _secretStore.read(
          SecretKeys.oauthTokens(OAuthProviderId.google.name),
        ),
      );
      final user = await GoogleSignIn.instance.authenticate();
      final allScopes = {
        'openid',
        'email',
        'profile',
        ...?existing?.grantedScopes,
        ...scopes,
      };
      final authz = await user.authorizationClient.authorizeScopes(
        allScopes.toList(),
      );
      final tokenSet = OAuthTokenSet(
        provider: OAuthProviderId.google,
        accessToken: authz.accessToken,
        expiresAtUtc: DateTime.now().toUtc().add(const Duration(minutes: 55)),
        email: user.email,
        displayName: user.displayName,
        grantedScopes: allScopes,
      );
      await _secretStore.write(
        SecretKeys.oauthTokens(OAuthProviderId.google.name),
        jsonEncode(tokenSet.toJson()),
      );
      final account = tokenSet.toAccount();
      _accountController.add(account);
      return account;
    } on GoogleSignInException catch (e) {
      final cancelled = e.code == GoogleSignInExceptionCode.canceled;
      throw OAuthException(
        cancelled ? '로그인이 취소되었습니다.' : (e.description ?? 'Google 로그인 실패'),
        cancelled: cancelled,
      );
    }
  }

  @override
  Future<String> accessToken({
    required Set<String> scopes,
    bool forceRefresh = false,
    bool interactive = false,
  }) async {
    final raw = await _secretStore.read(
      SecretKeys.oauthTokens(OAuthProviderId.google.name),
    );
    final existing = OAuthTokenSet.tryParse(raw);
    if (existing == null) {
      throw const OAuthSilentRefreshFailedException('Google 계정이 연결되어 있지 않습니다.');
    }
    if (!forceRefresh &&
        !existing.isExpiredOrExpiringSoon &&
        OAuthScopes.hasAllScopes(existing.grantedScopes, scopes)) {
      return existing.accessToken;
    }
    if (!interactive &&
        !OAuthScopes.hasAllScopes(existing.grantedScopes, scopes)) {
      throw const OAuthSilentRefreshFailedException(
        '추가 권한이 필요합니다. 설정에서 계정을 다시 연결해 주세요.',
      );
    }
    await _ensureInitialized();
    try {
      if (!interactive) {
        final silentAuthz = await GoogleSignIn.instance.authorizationClient
            .authorizationForScopes(scopes.toList());
        if (silentAuthz == null) {
          TdayLog.warning(
            'AndroidGoogleOAuthSession.accessToken',
            'Silent authorizationForScopes returned null; marking needsReauth',
          );
          throw const OAuthSilentRefreshFailedException();
        }
        final updated = existing.copyWith(
          accessToken: silentAuthz.accessToken,
          expiresAtUtc: DateTime.now().toUtc().add(const Duration(minutes: 55)),
          grantedScopes: {...existing.grantedScopes, ...scopes},
        );
        await _secretStore.write(
          SecretKeys.oauthTokens(OAuthProviderId.google.name),
          jsonEncode(updated.toJson()),
        );
        return updated.accessToken;
      }

      var user = await GoogleSignIn.instance.attemptLightweightAuthentication();
      user ??= await GoogleSignIn.instance.authenticate();
      var authz = await user.authorizationClient.authorizationForScopes(
        scopes.toList(),
      );
      authz ??= await user.authorizationClient.authorizeScopes(scopes.toList());
      final updated = existing.copyWith(
        accessToken: authz.accessToken,
        expiresAtUtc: DateTime.now().toUtc().add(const Duration(minutes: 55)),
        grantedScopes: {...existing.grantedScopes, ...scopes},
      );
      await _secretStore.write(
        SecretKeys.oauthTokens(OAuthProviderId.google.name),
        jsonEncode(updated.toJson()),
      );
      return updated.accessToken;
    } on GoogleSignInException catch (e) {
      final cancelled = e.code == GoogleSignInExceptionCode.canceled;
      if (!interactive) {
        TdayLog.warning(
          'AndroidGoogleOAuthSession.accessToken',
          'Silent Google sign-in refresh failed (${e.code.name})',
        );
        throw const OAuthSilentRefreshFailedException();
      }
      throw OAuthException(
        cancelled ? '로그인이 취소되었습니다.' : (e.description ?? 'Google 인증 갱신 실패'),
        cancelled: cancelled,
        needsReauth: !cancelled,
      );
    } on OAuthSilentRefreshFailedException {
      rethrow;
    } catch (e) {
      if (!interactive) {
        TdayLog.warning(
          'AndroidGoogleOAuthSession.accessToken',
          'Silent authorizationClient error: $e',
        );
        throw const OAuthSilentRefreshFailedException();
      }
      rethrow;
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _ensureInitialized();
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // Ignore if not initialized.
    }
    await _secretStore.delete(
      SecretKeys.oauthTokens(OAuthProviderId.google.name),
    );
    _accountController.add(null);
  }
}

/// Android Microsoft [OAuthSession] using `flutter_web_auth_2` with custom
/// scheme `com.byhadong.tday://oauth`.
class AndroidMicrosoftOAuthSession implements OAuthSession {
  AndroidMicrosoftOAuthSession({
    required this._endpoints,
    required this._secretStore,
    required this._configLoader,
    http.Client? httpClient,
  }) : _httpClient = httpClient ?? http.Client();

  static const callbackScheme = 'com.byhadong.tday';
  static const redirectUri = 'com.byhadong.tday://oauth';

  final CloudEndpoints _endpoints;
  final SecretStore _secretStore;
  final OAuthConfigLoader _configLoader;
  final http.Client _httpClient;
  final _accountController = StreamController<OAuthAccount?>.broadcast();

  String get _secretKey =>
      SecretKeys.oauthTokens(OAuthProviderId.microsoft.name);

  @override
  Stream<OAuthAccount?> get accountChanges => _accountController.stream;

  @override
  Future<OAuthAccount?> currentAccount() async {
    final raw = await _secretStore.read(_secretKey);
    return OAuthTokenSet.tryParse(raw)?.toAccount();
  }

  @override
  Future<OAuthAccount> signIn({required Set<String> scopes}) async {
    final config = await _configLoader();
    if (config.microsoftClientId.isEmpty) {
      throw const OAuthException(
        'Microsoft Client ID가 설정되지 않았습니다. '
        'TDAY_MS_CLIENT_ID를 전달하거나 "고급: OAuth 클라이언트 설정"에서 입력해 주세요.',
      );
    }
    final existing = OAuthTokenSet.tryParse(
      await _secretStore.read(_secretKey),
    );
    final requestedScopes = {
      'offline_access',
      'User.Read',
      ...?existing?.grantedScopes,
      ...scopes,
    };

    final verifier = _randomToken(48);
    final challenge = base64UrlEncode(
      sha256.convert(utf8.encode(verifier)).bytes,
    ).replaceAll('=', '');
    final state = _randomToken(24);

    final authUri = Uri.parse(_endpoints.msAuthorizeEndpoint).replace(
      queryParameters: {
        'client_id': config.microsoftClientId,
        'redirect_uri': redirectUri,
        'response_type': 'code',
        'scope': requestedScopes.join(' '),
        'state': state,
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
      },
    );

    final resultUrl = await FlutterWebAuth2.authenticate(
      url: authUri.toString(),
      callbackUrlScheme: callbackScheme,
    );
    final resultUri = Uri.parse(resultUrl);
    if (resultUri.queryParameters['state'] != state) {
      throw const OAuthException('OAuth state mismatch.');
    }
    final error = resultUri.queryParameters['error'];
    if (error != null) {
      throw OAuthException(
        error == 'access_denied' ? '로그인이 취소되었습니다.' : 'OAuth error: $error',
        cancelled: error == 'access_denied',
      );
    }
    final code = resultUri.queryParameters['code'];
    if (code == null || code.isEmpty) {
      throw const OAuthException('인증 코드를 받지 못했습니다.');
    }

    final tokenRes = await _httpClient.post(
      Uri.parse(_endpoints.msTokenEndpoint),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': redirectUri,
        'client_id': config.microsoftClientId,
        'code_verifier': verifier,
      },
    );
    if (tokenRes.statusCode < 200 || tokenRes.statusCode >= 300) {
      throw OAuthException('토큰 교환 실패 (HTTP ${tokenRes.statusCode})');
    }
    final tokenJson = jsonDecode(tokenRes.body) as Map<String, dynamic>;
    final accessToken = tokenJson['access_token'] as String?;
    if (accessToken == null || accessToken.isEmpty) {
      throw const OAuthException('토큰 응답에 access_token이 없습니다.');
    }
    final expiresIn = (tokenJson['expires_in'] as num?)?.toInt() ?? 3600;
    final refreshToken =
        tokenJson['refresh_token'] as String? ?? existing?.refreshToken;

    final meRes = await _httpClient.get(
      Uri.parse('${_endpoints.msGraphBase}/me'),
      headers: {'Authorization': 'Bearer $accessToken'},
    );
    final meJson = meRes.statusCode == 200
        ? jsonDecode(meRes.body) as Map<String, dynamic>
        : <String, dynamic>{};
    final email =
        (meJson['mail'] as String?) ??
        (meJson['userPrincipalName'] as String?) ??
        'unknown@outlook.com';
    final displayName = meJson['displayName'] as String?;

    final tokenSet = OAuthTokenSet(
      provider: OAuthProviderId.microsoft,
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAtUtc: DateTime.now().toUtc().add(Duration(seconds: expiresIn)),
      email: email,
      displayName: displayName,
      grantedScopes: requestedScopes,
    );
    await _secretStore.write(_secretKey, jsonEncode(tokenSet.toJson()));
    final account = tokenSet.toAccount();
    _accountController.add(account);
    return account;
  }

  @override
  Future<String> accessToken({
    required Set<String> scopes,
    bool forceRefresh = false,
    bool interactive = false,
  }) async {
    final existing = OAuthTokenSet.tryParse(
      await _secretStore.read(_secretKey),
    );
    if (existing == null) {
      throw const OAuthException(
        'Microsoft 계정이 연결되어 있지 않습니다.',
        needsReauth: true,
      );
    }
    if (!OAuthScopes.hasAllScopes(existing.grantedScopes, scopes)) {
      throw const OAuthException(
        '추가 권한이 필요합니다. 계정을 다시 연결해 주세요.',
        needsReauth: true,
      );
    }
    if (!forceRefresh && !existing.isExpiredOrExpiringSoon) {
      return existing.accessToken;
    }
    final refreshToken = existing.refreshToken;
    if (refreshToken == null || refreshToken.isEmpty) {
      throw const OAuthException('인증이 만료되었습니다. 다시 연결해 주세요.', needsReauth: true);
    }
    final config = await _configLoader();
    final res = await _httpClient.post(
      Uri.parse(_endpoints.msTokenEndpoint),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'grant_type': 'refresh_token',
        'refresh_token': refreshToken,
        'client_id': config.microsoftClientId,
      },
    );
    if (res.statusCode == 400 || res.statusCode == 401) {
      throw const OAuthException('인증이 만료되었습니다. 다시 연결해 주세요.', needsReauth: true);
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw OAuthException('토큰 갱신 실패 (HTTP ${res.statusCode})');
    }
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final newAccess = json['access_token'] as String?;
    if (newAccess == null || newAccess.isEmpty) {
      throw const OAuthException(
        '토큰 갱신에 실패했습니다. 다시 연결해 주세요.',
        needsReauth: true,
      );
    }
    final expiresIn = (json['expires_in'] as num?)?.toInt() ?? 3600;
    final updated = existing.copyWith(
      accessToken: newAccess,
      refreshToken: json['refresh_token'] as String? ?? refreshToken,
      expiresAtUtc: DateTime.now().toUtc().add(Duration(seconds: expiresIn)),
    );
    await _secretStore.write(_secretKey, jsonEncode(updated.toJson()));
    return updated.accessToken;
  }

  @override
  Future<void> signOut() async {
    await _secretStore.delete(_secretKey);
    _accountController.add(null);
  }

  static String _randomToken(int byteLength) {
    final rng = Random.secure();
    final bytes = List<int>.generate(byteLength, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }
}
