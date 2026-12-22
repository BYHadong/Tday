import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tday/core/platform/cloud_endpoints.dart';
import 'package:tday/core/platform/oauth/oauth_config.dart';
import 'package:tday/core/platform/oauth/oauth_session.dart';
import 'package:tday/core/platform/oauth/pkce_loopback_oauth_session.dart';
import 'package:tday/core/platform/secret_store.dart';

void main() {
  group('PkceLoopbackOAuthSession', () {
    test(
      'signs in via PKCE loopback, stores tokens, refreshes, and signs out',
      () async {
        final secretStore = InMemorySecretStore();
        var tokenCalls = 0;
        var revokeCalled = false;

        final client = MockClient((request) async {
          final path = request.url.path;
          if (path == '/google-oauth/token') {
            tokenCalls++;
            final form = Uri.splitQueryString(request.body);
            if (form['grant_type'] == 'authorization_code') {
              expect(form['code'], 'test-code-123');
              expect(form['code_verifier'], isNotEmpty);
              return http.Response(
                jsonEncode({
                  'access_token': 'acc-1',
                  'refresh_token': 'ref-1',
                  'expires_in': 3600,
                  'scope': 'openid email profile',
                }),
                200,
              );
            }
            if (form['grant_type'] == 'refresh_token') {
              expect(form['refresh_token'], 'ref-1');
              return http.Response(
                jsonEncode({'access_token': 'acc-2', 'expires_in': 3600}),
                200,
              );
            }
          }
          if (path == '/googleapis/oauth2/v3/userinfo') {
            expect(request.headers['Authorization'], 'Bearer acc-1');
            return http.Response(
              jsonEncode({'email': 'alice@gmail.com', 'name': 'Alice'}),
              200,
            );
          }
          if (path == '/google-oauth/revoke') {
            revokeCalled = true;
            return http.Response(jsonEncode({'ok': true}), 200);
          }
          return http.Response('Not found', 404);
        });

        const endpoints = CloudEndpoints(
          googleAuthEndpoint: 'http://127.0.0.1:8781/google-oauth/auth',
          googleTokenEndpoint: 'http://127.0.0.1:8781/google-oauth/token',
          googleRevokeEndpoint: 'http://127.0.0.1:8781/google-oauth/revoke',
          googleApisBase: 'http://127.0.0.1:8781/googleapis',
          gmailBase: 'http://127.0.0.1:8781/gmail',
          msAuthorizeEndpoint: 'http://127.0.0.1:8781/ms-login/authorize',
          msTokenEndpoint: 'http://127.0.0.1:8781/ms-login/token',
          msGraphBase: 'http://127.0.0.1:8781/graph',
          openAiBase: 'http://127.0.0.1:8781/openai',
          geminiBase: 'http://127.0.0.1:8781/gemini',
          anthropicBase: 'http://127.0.0.1:8781/anthropic',
          isFake: true,
        );

        final session = PkceLoopbackOAuthSession(
          provider: OAuthProviderId.google,
          endpoints: endpoints,
          secretStore: secretStore,
          configLoader: () async => const OAuthClientConfig(
            googleDesktopClientId: 'cid',
            googleDesktopClientSecret: 'csec',
          ),
          httpClient: client,
          launchAuthUrl: (authUri) async {
            final redirect = Uri.parse(
              authUri.queryParameters['redirect_uri']!,
            );
            final state = authUri.queryParameters['state']!;
            final callbackUri = redirect.replace(
              queryParameters: {'code': 'test-code-123', 'state': state},
            );
            // Simulate browser hitting the loopback server.
            await http.get(callbackUri);
            return true;
          },
        );

        final account = await session.signIn(scopes: {'openid', 'email'});
        expect(account.email, 'alice@gmail.com');
        expect(account.displayName, 'Alice');
        expect(tokenCalls, 1);

        final token = await session.accessToken(scopes: {'email'});
        expect(token, 'acc-1');

        await session.signOut();
        expect(revokeCalled, isTrue);
        expect(await session.currentAccount(), isNull);
      },
    );

    test(
      'throws clear message when client ID is missing in production',
      () async {
        final session = PkceLoopbackOAuthSession(
          provider: OAuthProviderId.google,
          endpoints: const CloudEndpoints.production(),
          secretStore: InMemorySecretStore(),
          configLoader: () async => const OAuthClientConfig(),
        );

        expect(
          () => session.signIn(scopes: {'openid'}),
          throwsA(
            isA<OAuthException>().having(
              (e) => e.message,
              'message',
              contains('TDAY_GOOGLE_DESKTOP_CLIENT_ID'),
            ),
          ),
        );
      },
    );

    test('OAuthScopes handles superset hierarchies and missingScopes', () {
      expect(
        OAuthScopes.hasAllScopes({
          'https://www.googleapis.com/auth/calendar',
        }, OAuthScopes.googleCalendar),
        isTrue,
      );
      expect(
        OAuthScopes.hasAllScopes({
          'https://www.googleapis.com/auth/calendar.readonly',
        }, OAuthScopes.googleCalendarList),
        isTrue,
      );
      expect(
        OAuthScopes.hasAllScopes({
          'https://www.googleapis.com/auth/drive',
        }, OAuthScopes.googleDrive),
        isTrue,
      );
      expect(
        OAuthScopes.hasAllScopes({
          'https://www.googleapis.com/auth/gmail.modify',
        }, OAuthScopes.gmailReadonly),
        isTrue,
      );
      expect(
        OAuthScopes.missingScopes(
          OAuthScopes.googleCalendarEvents,
          OAuthScopes.googleCalendar,
        ),
        OAuthScopes.googleCalendarList,
      );
    });

    test('OAuthClientConfig.resolve loads local defines fallback and prefers overrides', () async {
      final tempDir = await Directory.systemTemp.createTemp('tday_oauth_');
      addTearDown(() => tempDir.delete(recursive: true));
      final definesFile = File(
        '${tempDir.path}${Platform.pathSeparator}dart_defines.local.json',
      );
      await definesFile.writeAsString(
        jsonEncode({
          'TDAY_GOOGLE_DESKTOP_CLIENT_ID': 'local-desktop-id',
          'TDAY_GOOGLE_DESKTOP_CLIENT_SECRET': 'local-desktop-secret',
          'TDAY_GOOGLE_SERVER_CLIENT_ID': 'local-server-id',
          'TDAY_MS_CLIENT_ID': 'local-ms-id',
        }),
      );

      final resolved = await OAuthClientConfig.resolve(
        secretStore: InMemorySecretStore(),
        localDefinesPath: definesFile.path,
      );
      expect(resolved.googleDesktopClientId, 'local-desktop-id');
      expect(resolved.googleDesktopClientSecret, 'local-desktop-secret');
      expect(resolved.googleServerClientId, 'local-server-id');
      expect(resolved.microsoftClientId, 'local-ms-id');

      final overridden = await OAuthClientConfig.resolve(
        secretStore: InMemorySecretStore(),
        googleDesktopClientIdOverride: 'override-desktop-id',
        localDefinesPath: definesFile.path,
      );
      expect(overridden.googleDesktopClientId, 'override-desktop-id');
      expect(overridden.googleDesktopClientSecret, 'local-desktop-secret');
    });

    test(
      'accessToken refreshes expired token before healing scopes via tokeninfo',
      () async {
        final secretStore = InMemorySecretStore();
        await secretStore.write(
          SecretKeys.oauthTokens('google'),
          jsonEncode({
            'provider': 'google',
            'accessToken': 'expired-acc',
            'refreshToken': 'ref-1',
            'expiresAtUtc': DateTime.now()
                .toUtc()
                .subtract(const Duration(hours: 2))
                .toIso8601String(),
            'email': 'alice@gmail.com',
            'grantedScopes': ['openid', 'email', 'profile'],
          }),
        );

        var refreshCalled = false;
        var tokenInfoToken = '';
        final client = MockClient((request) async {
          if (request.url.path == '/google-oauth/token') {
            refreshCalled = true;
            return http.Response(
              jsonEncode({'access_token': 'fresh-acc', 'expires_in': 3600}),
              200,
            );
          }
          if (request.url.path == '/tokeninfo') {
            tokenInfoToken = request.url.queryParameters['access_token'] ?? '';
            return http.Response(
              jsonEncode({
                'scope': 'openid email profile https://www.googleapis.com/auth/calendar.events',
              }),
              200,
            );
          }
          return http.Response('Not found', 404);
        });

        const endpoints = CloudEndpoints(
          googleAuthEndpoint: 'http://127.0.0.1:8781/google-oauth/auth',
          googleTokenEndpoint: 'http://127.0.0.1:8781/google-oauth/token',
          googleRevokeEndpoint: 'http://127.0.0.1:8781/google-oauth/revoke',
          googleApisBase: 'http://127.0.0.1:8781/googleapis',
          gmailBase: 'http://127.0.0.1:8781/gmail',
          msAuthorizeEndpoint: 'http://127.0.0.1:8781/ms-login/authorize',
          msTokenEndpoint: 'http://127.0.0.1:8781/ms-login/token',
          msGraphBase: 'http://127.0.0.1:8781/graph',
          openAiBase: 'http://127.0.0.1:8781/openai',
          geminiBase: 'http://127.0.0.1:8781/gemini',
          anthropicBase: 'http://127.0.0.1:8781/anthropic',
          isFake: true,
        );

        final session = PkceLoopbackOAuthSession(
          provider: OAuthProviderId.google,
          endpoints: endpoints,
          secretStore: secretStore,
          configLoader: () async =>
              const OAuthClientConfig(googleDesktopClientId: 'cid'),
          httpClient: client,
        );

        final token = await session.accessToken(
          scopes: OAuthScopes.googleCalendarEvents,
        );
        expect(refreshCalled, isTrue);
        expect(tokenInfoToken, 'fresh-acc');
        expect(token, 'fresh-acc');
      },
    );

    test('accessToken throws missing config error when clientId is empty in production', () async {
      final secretStore = InMemorySecretStore();
      await secretStore.write(
        SecretKeys.oauthTokens('google'),
        jsonEncode({
          'provider': 'google',
          'accessToken': 'expired-acc',
          'refreshToken': 'ref-1',
          'expiresAtUtc': DateTime.now()
              .toUtc()
              .subtract(const Duration(hours: 2))
              .toIso8601String(),
          'email': 'alice@gmail.com',
          'grantedScopes': ['openid', 'email', 'profile'],
        }),
      );

      final session = PkceLoopbackOAuthSession(
        provider: OAuthProviderId.google,
        endpoints: const CloudEndpoints.production(),
        secretStore: secretStore,
        configLoader: () async => const OAuthClientConfig(),
      );

      expect(
        () => session.accessToken(scopes: OAuthScopes.googleBase),
        throwsA(
          isA<OAuthException>().having(
            (e) => e.message,
            'message',
            contains('TDAY_GOOGLE_DESKTOP_CLIENT_ID'),
          ),
        ),
      );
    });

    test('signIn succeeds with calendar.events + tasks even without optional calendarlist.readonly', () async {
      final secretStore = InMemorySecretStore();
      final client = MockClient((request) async {
        if (request.url.path == '/google-oauth/token') {
          return http.Response(
            jsonEncode({
              'access_token': 'acc-multi',
              'refresh_token': 'ref-multi',
              'expires_in': 3600,
              'scope': 'openid email profile https://www.googleapis.com/auth/calendar.events https://www.googleapis.com/auth/tasks',
            }),
            200,
          );
        }
        if (request.url.path == '/googleapis/oauth2/v3/userinfo') {
          return http.Response(
            jsonEncode({'email': 'alice@gmail.com', 'name': 'Alice'}),
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      const endpoints = CloudEndpoints(
        googleAuthEndpoint: 'http://127.0.0.1:8781/google-oauth/auth',
        googleTokenEndpoint: 'http://127.0.0.1:8781/google-oauth/token',
        googleRevokeEndpoint: 'http://127.0.0.1:8781/google-oauth/revoke',
        googleApisBase: 'http://127.0.0.1:8781/googleapis',
        gmailBase: 'http://127.0.0.1:8781/gmail',
        msAuthorizeEndpoint: 'http://127.0.0.1:8781/ms-login/authorize',
        msTokenEndpoint: 'http://127.0.0.1:8781/ms-login/token',
        msGraphBase: 'http://127.0.0.1:8781/graph',
        openAiBase: 'http://127.0.0.1:8781/openai',
        geminiBase: 'http://127.0.0.1:8781/gemini',
        anthropicBase: 'http://127.0.0.1:8781/anthropic',
        isFake: true,
      );

      final session = PkceLoopbackOAuthSession(
        provider: OAuthProviderId.google,
        endpoints: endpoints,
        secretStore: secretStore,
        configLoader: () async =>
            const OAuthClientConfig(googleDesktopClientId: 'cid'),
        httpClient: client,
        launchAuthUrl: (authUri) async {
          final redirect = Uri.parse(authUri.queryParameters['redirect_uri']!);
          final state = authUri.queryParameters['state']!;
          await http.get(
            redirect.replace(
              queryParameters: {'code': 'code-multi', 'state': state},
            ),
          );
          return true;
        },
      );

      final account = await session.signIn(
        scopes: {...OAuthScopes.googleCalendar, ...OAuthScopes.googleTasks},
      );
      expect(
        OAuthScopes.hasAllScopes(
          account.grantedScopes,
          OAuthScopes.googleCalendarEvents,
        ),
        isTrue,
      );
      expect(
        OAuthScopes.hasAllScopes(
          account.grantedScopes,
          OAuthScopes.googleTasks,
        ),
        isTrue,
      );
    });
  });
}
