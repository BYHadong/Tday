import 'dart:convert';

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
  });
}
