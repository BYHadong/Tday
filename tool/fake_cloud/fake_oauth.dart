import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'server.dart';

class _IssuedCode {
  _IssuedCode({
    required this.provider,
    required this.codeChallenge,
    required this.scope,
  });

  final String provider;
  final String codeChallenge;
  final String scope;
}

final Map<String, _IssuedCode> _issuedCodes = {};
int _codeSeq = 0;

Future<void> handleFakeOAuth(HttpRequest request, FakeCloudState state) async {
  final path = request.uri.path;

  if (path == '/google-oauth/auth' || path == '/ms-login/authorize') {
    final provider = path.startsWith('/google-oauth') ? 'google' : 'microsoft';
    final redirectUri = request.uri.queryParameters['redirect_uri'];
    final stateParam = request.uri.queryParameters['state'] ?? '';
    final challenge = request.uri.queryParameters['code_challenge'] ?? '';
    final scope = request.uri.queryParameters['scope'] ?? '';

    if (redirectUri == null || redirectUri.isEmpty) {
      sendJson(request.response, HttpStatus.badRequest, {
        'error': 'invalid_request',
        'error_description': 'Missing redirect_uri',
      });
      return;
    }

    final code = 'fake-code-$provider-${++_codeSeq}';
    _issuedCodes[code] = _IssuedCode(
      provider: provider,
      codeChallenge: challenge,
      scope: scope,
    );

    final target = Uri.parse(redirectUri).replace(
      queryParameters: {
        ...Uri.parse(redirectUri).queryParameters,
        'code': code,
        if (stateParam.isNotEmpty) 'state': stateParam,
      },
    );
    request.response.statusCode = HttpStatus.found;
    request.response.headers.set(HttpHeaders.locationHeader, target.toString());
    await request.response.close();
    return;
  }

  if (path == '/google-oauth/token' || path == '/ms-login/token') {
    final provider = path.startsWith('/google-oauth') ? 'google' : 'microsoft';
    final rawBody = await utf8.decoder.bind(request).join();
    final form = Uri.splitQueryString(rawBody);
    final grantType = form['grant_type'];

    if (grantType == 'authorization_code') {
      final code = form['code'] ?? '';
      final verifier = form['code_verifier'] ?? '';
      final issued = _issuedCodes.remove(code);
      if (issued == null) {
        sendJson(request.response, HttpStatus.badRequest, {
          'error': 'invalid_grant',
          'error_description': 'Unknown or expired authorization code',
        });
        return;
      }
      if (issued.codeChallenge.isNotEmpty) {
        final expected = base64UrlEncode(
          sha256.convert(utf8.encode(verifier)).bytes,
        ).replaceAll('=', '');
        if (expected != issued.codeChallenge) {
          sendJson(request.response, HttpStatus.badRequest, {
            'error': 'invalid_grant',
            'error_description': 'PKCE code_verifier mismatch',
          });
          return;
        }
      }

      sendJson(request.response, HttpStatus.ok, {
        'access_token': 'fake-access-$provider-${++_codeSeq}',
        'refresh_token': 'fake-refresh-$provider',
        'expires_in': 3600,
        'token_type': 'Bearer',
        'scope': issued.scope,
      });
      return;
    }

    if (grantType == 'refresh_token') {
      final refreshToken = form['refresh_token'] ?? '';
      if (refreshToken.isEmpty) {
        sendJson(request.response, HttpStatus.badRequest, {
          'error': 'invalid_grant',
          'error_description': 'Missing refresh_token',
        });
        return;
      }
      sendJson(request.response, HttpStatus.ok, {
        'access_token': 'fake-access-$provider-${++_codeSeq}',
        'refresh_token': refreshToken,
        'expires_in': 3600,
        'token_type': 'Bearer',
      });
      return;
    }

    sendJson(request.response, HttpStatus.badRequest, {
      'error': 'unsupported_grant_type',
    });
    return;
  }

  if (path == '/google-oauth/revoke') {
    sendJson(request.response, HttpStatus.ok, {'ok': true});
    return;
  }

  if (path == '/googleapis/oauth2/v3/userinfo') {
    final auth = request.headers.value(HttpHeaders.authorizationHeader) ?? '';
    if (!auth.startsWith('Bearer ')) {
      sendJson(request.response, HttpStatus.unauthorized, {
        'error': 'unauthorized',
      });
      return;
    }
    sendJson(request.response, HttpStatus.ok, {
      'sub': 'fake-google-user-1',
      'email': 'tday.user@gmail.com',
      'name': 'Tday User',
    });
    return;
  }

  if (path == '/graph/me') {
    final auth = request.headers.value(HttpHeaders.authorizationHeader) ?? '';
    if (!auth.startsWith('Bearer ')) {
      sendJson(request.response, HttpStatus.unauthorized, {
        'error': 'unauthorized',
      });
      return;
    }
    sendJson(request.response, HttpStatus.ok, {
      'id': 'fake-ms-user-1',
      'mail': 'tday.user@outlook.com',
      'userPrincipalName': 'tday.user@outlook.com',
      'displayName': 'Tday User',
    });
    return;
  }

  sendNotImplemented(request, 'fake_oauth');
}
