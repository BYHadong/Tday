import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../cloud_endpoints.dart';
import '../secret_store.dart';
import 'oauth_config.dart';
import 'oauth_session.dart';
import 'oauth_tokens.dart';

typedef AuthUrlLauncher = Future<bool> Function(Uri uri);
typedef OAuthConfigLoader = Future<OAuthClientConfig> Function();

/// Desktop & fake-mode [OAuthSession] using Authorization Code + PKCE (S256)
/// with a loopback `HttpServer` on `127.0.0.1:<random port>`.
class PkceLoopbackOAuthSession implements OAuthSession {
  PkceLoopbackOAuthSession({
    required this.provider,
    required this._endpoints,
    required this._secretStore,
    required this._configLoader,
    http.Client? httpClient,
    AuthUrlLauncher? launchAuthUrl,
    this._authTimeout = const Duration(minutes: 2),
  }) : _httpClient = httpClient ?? http.Client(),
       _launchAuthUrl =
           launchAuthUrl ??
           ((uri) => launchUrl(uri, mode: LaunchMode.externalApplication));

  final OAuthProviderId provider;
  final CloudEndpoints _endpoints;
  final SecretStore _secretStore;
  final OAuthConfigLoader _configLoader;
  final http.Client _httpClient;
  final AuthUrlLauncher _launchAuthUrl;
  final Duration _authTimeout;

  final _accountController = StreamController<OAuthAccount?>.broadcast();

  @override
  Stream<OAuthAccount?> get accountChanges => _accountController.stream;

  String get _secretKey => SecretKeys.oauthTokens(provider.name);

  @override
  Future<OAuthAccount?> currentAccount() async {
    final tokens = await _readTokens();
    return tokens?.toAccount();
  }

  @override
  Future<OAuthAccount> signIn({required Set<String> scopes}) async {
    final config = await _configLoader();
    final clientId = _resolveClientId(config);
    if (clientId.isEmpty && !_endpoints.isFake) {
      throw OAuthException(_missingConfigMessage());
    }
    final effectiveClientId = clientId.isNotEmpty
        ? clientId
        : 'fake-${provider.name}-client-id';

    final existing = await _readTokens();
    final requestedScopes = {
      ..._baseScopes(),
      ...?existing?.grantedScopes,
      ...scopes,
    };

    final verifier = _generateCodeVerifier();
    final challenge = _codeChallengeS256(verifier);
    final state = _generateRandomToken(24);

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirectUri = 'http://127.0.0.1:${server.port}/callback';

    try {
      final authUri = _buildAuthUri(
        clientId: effectiveClientId,
        redirectUri: redirectUri,
        scopes: requestedScopes,
        state: state,
        codeChallenge: challenge,
      );

      final codeCompleter = Completer<String>();
      late final StreamSubscription<HttpRequest> sub;
      sub = server.listen((request) async {
        if (request.uri.path != '/callback') {
          request.response
            ..statusCode = HttpStatus.notFound
            ..close();
          return;
        }
        final params = request.uri.queryParameters;
        final returnedState = params['state'];
        final error = params['error'];
        final code = params['code'];

        if (returnedState != state) {
          await _sendHtml(
            request.response,
            HttpStatus.badRequest,
            '인증 상태(state)가 일치하지 않습니다. 창을 닫고 다시 시도해 주세요.',
          );
          if (!codeCompleter.isCompleted) {
            codeCompleter.completeError(
              const OAuthException('OAuth state mismatch.'),
            );
          }
          return;
        }

        if (error != null) {
          final cancelled = error == 'access_denied';
          await _sendHtml(
            request.response,
            HttpStatus.ok,
            cancelled
                ? '로그인이 취소되었습니다. 앱으로 돌아가 주세요.'
                : '인증 중 오류가 발생했습니다 ($error).',
          );
          if (!codeCompleter.isCompleted) {
            codeCompleter.completeError(
              OAuthException(
                cancelled ? '로그인이 취소되었습니다.' : 'OAuth error: $error',
                cancelled: cancelled,
              ),
            );
          }
          return;
        }

        if (code == null || code.isEmpty) {
          await _sendHtml(
            request.response,
            HttpStatus.badRequest,
            '인증 코드를 받지 못했습니다. 창을 닫고 다시 시도해 주세요.',
          );
          if (!codeCompleter.isCompleted) {
            codeCompleter.completeError(
              const OAuthException('Missing authorization code.'),
            );
          }
          return;
        }

        await _sendHtml(
          request.response,
          HttpStatus.ok,
          'Tday 계정 연결이 완료되었습니다. 이 창을 닫고 앱으로 돌아가 주세요.',
        );
        if (!codeCompleter.isCompleted) {
          codeCompleter.complete(code);
        }
      });

      final launched = await _launchAuthUrl(authUri);
      if (!launched) {
        await sub.cancel();
        throw const OAuthException('브라우저를 열 수 없습니다.');
      }

      final code = await codeCompleter.future.timeout(
        _authTimeout,
        onTimeout: () => throw const OAuthException(
          '로그인 시간이 초과되었습니다. 다시 시도해 주세요.',
          cancelled: true,
        ),
      );
      await sub.cancel();

      final tokenResponse = await _exchangeCode(
        code: code,
        verifier: verifier,
        redirectUri: redirectUri,
        clientId: effectiveClientId,
        clientSecret: provider == OAuthProviderId.google
            ? config.googleDesktopClientSecret
            : '',
      );

      final accessToken = tokenResponse['access_token'] as String?;
      if (accessToken == null || accessToken.isEmpty) {
        throw const OAuthException('토큰 응답에 access_token이 없습니다.');
      }
      final expiresIn = (tokenResponse['expires_in'] as num?)?.toInt() ?? 3600;
      final refreshToken =
          tokenResponse['refresh_token'] as String? ?? existing?.refreshToken;
      final scopeStr = tokenResponse['scope'] as String?;
      final hasReturnedScopes = scopeStr != null && scopeStr.trim().isNotEmpty;
      final returnedScopes = hasReturnedScopes
          ? scopeStr.trim().split(RegExp(r'\s+')).toSet()
          : requestedScopes;
      final mergedScopes = {...?existing?.grantedScopes, ...returnedScopes};

      final profile = await _fetchUserInfo(accessToken);
      final tokenSet = OAuthTokenSet(
        provider: provider,
        accessToken: accessToken,
        refreshToken: refreshToken,
        expiresAtUtc: DateTime.now().toUtc().add(Duration(seconds: expiresIn)),
        email: profile.$1,
        displayName: profile.$2,
        grantedScopes: mergedScopes,
      );

      await _writeTokens(tokenSet);
      final account = tokenSet.toAccount();
      _accountController.add(account);

      if (hasReturnedScopes) {
        final apiScopes = scopes.difference(_baseScopes());
        final requiredForSignIn = Set<String>.from(apiScopes)
          ..removeAll(OAuthScopes.googleCalendarList);
        if (requiredForSignIn.isNotEmpty &&
            !OAuthScopes.hasAllScopes(mergedScopes, requiredForSignIn)) {
          throw const OAuthException(
            '동의 화면에서 필요한 권한을 모두 체크해 주세요.',
            needsReauth: true,
          );
        }
      }
      return account;
    } finally {
      await server.close(force: true);
    }
  }

  @override
  Future<String> accessToken({
    required Set<String> scopes,
    bool forceRefresh = false,
    bool interactive = false,
  }) async {
    final existing = await _readTokens();
    if (existing == null) {
      throw OAuthException(
        '${provider.name} 계정이 연결되어 있지 않습니다.',
        needsReauth: true,
      );
    }
    var current = existing;
    if (forceRefresh || current.isExpiredOrExpiringSoon) {
      final refreshToken = current.refreshToken;
      if (refreshToken == null || refreshToken.isEmpty) {
        if (!OAuthScopes.hasAllScopes(current.grantedScopes, scopes)) {
          throw const OAuthException(
            '추가 권한이 필요합니다. "권한 허용"을 눌러 승인해 주세요.',
            needsReauth: true,
          );
        }
        throw const OAuthException(
          '인증이 만료되었습니다. 다시 연결해 주세요.',
          needsReauth: true,
        );
      }

      final config = await _configLoader();
      final clientId = _resolveClientId(config);
      if (clientId.isEmpty && !_endpoints.isFake) {
        throw OAuthException(_missingConfigMessage(), needsReauth: true);
      }
      final effectiveClientId = clientId.isNotEmpty
          ? clientId
          : 'fake-${provider.name}-client-id';

      final refreshed = await _refreshAccessToken(
        refreshToken: refreshToken,
        clientId: effectiveClientId,
        clientSecret: provider == OAuthProviderId.google
            ? config.googleDesktopClientSecret
            : '',
      );

      final newAccess = refreshed['access_token'] as String?;
      if (newAccess == null || newAccess.isEmpty) {
        throw const OAuthException(
          '토큰 갱신에 실패했습니다. 다시 연결해 주세요.',
          needsReauth: true,
        );
      }
      final expiresIn = (refreshed['expires_in'] as num?)?.toInt() ?? 3600;
      final refreshedScopeStr = refreshed['scope'] as String?;
      final refreshedScopes =
          refreshedScopeStr != null && refreshedScopeStr.trim().isNotEmpty
          ? refreshedScopeStr.trim().split(RegExp(r'\s+')).toSet()
          : const <String>{};
      final updated = current.copyWith(
        accessToken: newAccess,
        refreshToken: refreshed['refresh_token'] as String? ?? refreshToken,
        expiresAtUtc: DateTime.now().toUtc().add(Duration(seconds: expiresIn)),
        grantedScopes: {...current.grantedScopes, ...refreshedScopes},
      );
      await _writeTokens(updated);
      if (updated.grantedScopes.length != current.grantedScopes.length) {
        _accountController.add(updated.toAccount());
      }
      current = updated;
    }

    if (!OAuthScopes.hasAllScopes(current.grantedScopes, scopes)) {
      if (provider == OAuthProviderId.google) {
        final healed = await _healGoogleScopesFromTokenInfo(current);
        if (healed != null) {
          current = healed;
        }
      }
      if (!OAuthScopes.hasAllScopes(current.grantedScopes, scopes)) {
        throw const OAuthException(
          '추가 권한이 필요합니다. "권한 허용"을 눌러 승인해 주세요.',
          needsReauth: true,
        );
      }
    }
    return current.accessToken;
  }

  Future<OAuthTokenSet?> _healGoogleScopesFromTokenInfo(
    OAuthTokenSet current,
  ) async {
    try {
      final uri = Uri.parse(_endpoints.googleTokenEndpoint).replace(
        path: '/tokeninfo',
        queryParameters: {'access_token': current.accessToken},
      );
      final resp = await _httpClient
          .get(uri)
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return null;
      final body = jsonDecode(resp.body);
      if (body is! Map<String, Object?>) return null;
      final scopeStr = body['scope'] as String?;
      if (scopeStr == null || scopeStr.trim().isEmpty) return null;
      final tokenInfoScopes = scopeStr.trim().split(RegExp(r'\s+')).toSet();
      final merged = {...current.grantedScopes, ...tokenInfoScopes};
      if (merged.length == current.grantedScopes.length) return null;
      final healed = current.copyWith(grantedScopes: merged);
      await _writeTokens(healed);
      _accountController.add(healed.toAccount());
      return healed;
    } catch (_) {
      // Tokeninfo healing is best-effort; fall back to normal reauth error.
      return null;
    }
  }

  @override
  Future<void> signOut() async {
    final existing = await _readTokens();
    if (existing != null && provider == OAuthProviderId.google) {
      final tokenToRevoke = existing.refreshToken ?? existing.accessToken;
      try {
        await _httpClient.post(
          Uri.parse(_endpoints.googleRevokeEndpoint),
          headers: {'Content-Type': 'application/x-www-form-urlencoded'},
          body: {'token': tokenToRevoke},
        );
      } catch (_) {
        // Best-effort revocation; local deletion still proceeds.
      }
    }
    await _secretStore.delete(_secretKey);
    _accountController.add(null);
  }

  String _resolveClientId(OAuthClientConfig config) {
    return switch (provider) {
      OAuthProviderId.google => config.googleDesktopClientId,
      OAuthProviderId.microsoft => config.microsoftClientId,
    };
  }

  String _missingConfigMessage() {
    return switch (provider) {
      OAuthProviderId.google =>
        'Google Desktop Client ID가 설정되지 않았습니다. '
            'TDAY_GOOGLE_DESKTOP_CLIENT_ID를 전달하거나 아래 "고급: OAuth 클라이언트 설정"에서 입력해 주세요.',
      OAuthProviderId.microsoft =>
        'Microsoft Client ID가 설정되지 않았습니다. '
            'TDAY_MS_CLIENT_ID를 전달하거나 아래 "고급: OAuth 클라이언트 설정"에서 입력해 주세요.',
    };
  }

  Set<String> _baseScopes() {
    return switch (provider) {
      OAuthProviderId.google => {'openid', 'email', 'profile'},
      OAuthProviderId.microsoft => {'offline_access', 'User.Read'},
    };
  }

  Uri _buildAuthUri({
    required String clientId,
    required String redirectUri,
    required Set<String> scopes,
    required String state,
    required String codeChallenge,
  }) {
    final base = provider == OAuthProviderId.google
        ? _endpoints.googleAuthEndpoint
        : _endpoints.msAuthorizeEndpoint;
    final params = <String, String>{
      'client_id': clientId,
      'redirect_uri': redirectUri,
      'response_type': 'code',
      'scope': scopes.join(' '),
      'state': state,
      'code_challenge': codeChallenge,
      'code_challenge_method': 'S256',
      if (provider == OAuthProviderId.google) ...{
        'access_type': 'offline',
        'prompt': 'consent',
        'include_granted_scopes': 'true',
      },
    };
    return Uri.parse(base).replace(queryParameters: params);
  }

  Future<Map<String, dynamic>> _exchangeCode({
    required String code,
    required String verifier,
    required String redirectUri,
    required String clientId,
    required String clientSecret,
  }) async {
    final tokenUrl = provider == OAuthProviderId.google
        ? _endpoints.googleTokenEndpoint
        : _endpoints.msTokenEndpoint;
    final body = <String, String>{
      'grant_type': 'authorization_code',
      'code': code,
      'redirect_uri': redirectUri,
      'client_id': clientId,
      'code_verifier': verifier,
      if (clientSecret.isNotEmpty) 'client_secret': clientSecret,
    };
    final response = await _httpClient.post(
      Uri.parse(tokenUrl),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: body,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw OAuthException('토큰 교환 실패 (HTTP ${response.statusCode})');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> _refreshAccessToken({
    required String refreshToken,
    required String clientId,
    required String clientSecret,
  }) async {
    final tokenUrl = provider == OAuthProviderId.google
        ? _endpoints.googleTokenEndpoint
        : _endpoints.msTokenEndpoint;
    final body = <String, String>{
      'grant_type': 'refresh_token',
      'refresh_token': refreshToken,
      'client_id': clientId,
      if (clientSecret.isNotEmpty) 'client_secret': clientSecret,
    };
    final response = await _httpClient.post(
      Uri.parse(tokenUrl),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: body,
    );
    if (response.statusCode == 400 || response.statusCode == 401) {
      throw const OAuthException('인증이 만료되었습니다. 다시 연결해 주세요.', needsReauth: true);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw OAuthException('토큰 갱신 실패 (HTTP ${response.statusCode})');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<(String, String?)> _fetchUserInfo(String accessToken) async {
    final url = provider == OAuthProviderId.google
        ? '${_endpoints.googleApisBase}/oauth2/v3/userinfo'
        : '${_endpoints.msGraphBase}/me';
    final response = await _httpClient.get(
      Uri.parse(url),
      headers: {'Authorization': 'Bearer $accessToken'},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw OAuthException('사용자 정보 조회 실패 (HTTP ${response.statusCode})');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (provider == OAuthProviderId.google) {
      final email = data['email'] as String? ?? 'unknown@gmail.com';
      final name = data['name'] as String?;
      return (email, name);
    } else {
      final email =
          (data['mail'] as String?) ??
          (data['userPrincipalName'] as String?) ??
          'unknown@outlook.com';
      final name = data['displayName'] as String?;
      return (email, name);
    }
  }

  Future<OAuthTokenSet?> _readTokens() async {
    final raw = await _secretStore.read(_secretKey);
    return OAuthTokenSet.tryParse(raw);
  }

  Future<void> _writeTokens(OAuthTokenSet tokens) async {
    await _secretStore.write(_secretKey, jsonEncode(tokens.toJson()));
  }

  static String _generateCodeVerifier() => _generateRandomToken(48);

  static String _codeChallengeS256(String verifier) {
    final digest = sha256.convert(utf8.encode(verifier));
    return base64UrlEncode(digest.bytes).replaceAll('=', '');
  }

  static String _generateRandomToken(int byteLength) {
    final rng = Random.secure();
    final bytes = List<int>.generate(byteLength, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  static Future<void> _sendHtml(
    HttpResponse response,
    int status,
    String message,
  ) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.html;
    response.write(
      '<!doctype html><html><head><meta charset="utf-8">'
      '<title>Tday OAuth</title></head>'
      '<body style="font-family:sans-serif;padding:32px;text-align:center;">'
      '<h2>$message</h2></body></html>',
    );
    await response.close();
  }
}
