import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/navigation/navigation.dart';
import 'package:tday/core/platform/oauth/oauth_session.dart';
import 'package:tday/core/platform/secret_store.dart';
import 'package:tday/features/integrations/presentation/integrations_screen.dart';

import '../../helpers/fake_oauth_session.dart';

void main() {
  testWidgets(
    'IntegrationsScreen connects Google and toggles service with consent',
    (tester) async {
      final google = FakeOAuthSession(provider: OAuthProviderId.google);
      final ms = FakeOAuthSession(provider: OAuthProviderId.microsoft);
      final secretStore = InMemorySecretStore();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            googleOAuthSessionProvider.overrideWithValue(google),
            microsoftOAuthSessionProvider.overrideWithValue(ms),
            secretStoreProvider.overrideWithValue(secretStore),
          ],
          child: const MaterialApp(home: IntegrationsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('계정 연동'), findsOneWidget);
      expect(find.text('연결되지 않음'), findsNWidgets(2));

      // Connect Google
      await tester.tap(find.widgetWithText(FilledButton, '연결').first);
      await tester.pumpAndSettle();
      expect(find.text('연결 해제'), findsOneWidget);

      // Toggle Google Drive backup -> consent dialog -> agree
      await tester.tap(find.text('Google Drive 백업'));
      await tester.pumpAndSettle();
      expect(find.text('Google Drive 백업 사용 동의'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '동의 및 활성화'));
      await tester.pumpAndSettle();

      final switchTile = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Google Drive 백업'),
      );
      expect(switchTile.value, isTrue);
    },
  );

  testWidgets(
    'toggling Google Drive ON without login signs in with drive.file and cancelled login keeps switch OFF',
    (tester) async {
      final google = FakeOAuthSession(provider: OAuthProviderId.google);
      final ms = FakeOAuthSession(provider: OAuthProviderId.microsoft);
      final secretStore = InMemorySecretStore();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            googleOAuthSessionProvider.overrideWithValue(google),
            microsoftOAuthSessionProvider.overrideWithValue(ms),
            secretStoreProvider.overrideWithValue(secretStore),
          ],
          child: const MaterialApp(home: IntegrationsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Cancel login when toggling Google Drive ON -> switch stays OFF.
      google.nextError = const OAuthException('cancelled', cancelled: true);
      await tester.tap(find.text('Google Drive 백업'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '동의 및 활성화'));
      await tester.pumpAndSettle();

      var switchTile = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Google Drive 백업'),
      );
      expect(switchTile.value, isFalse);

      // Toggle Google Drive ON again -> succeeds and grants drive.file.
      await tester.tap(find.text('Google Drive 백업'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '동의 및 활성화'));
      await tester.pumpAndSettle();

      switchTile = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Google Drive 백업'),
      );
      expect(switchTile.value, isTrue);
      final acc = await google.currentAccount();
      expect(
        OAuthScopes.hasAllScopes(acc!.grantedScopes, OAuthScopes.googleDrive),
        isTrue,
      );
    },
  );

  testWidgets('IntegrationsScreen renders empty state', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          googleOAuthSessionProvider.overrideWithValue(
            FakeOAuthSession(provider: OAuthProviderId.google),
          ),
          microsoftOAuthSessionProvider.overrideWithValue(
            FakeOAuthSession(provider: OAuthProviderId.microsoft),
          ),
          secretStoreProvider.overrideWithValue(InMemorySecretStore()),
          uiStateModeProvider.overrideWith(
            () => _FixedUiStateModeNotifier(UiStateMode.empty),
          ),
        ],
        child: const MaterialApp(home: IntegrationsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('기록이 아직 없습니다'), findsOneWidget);
  });
}

class _FixedUiStateModeNotifier extends UiStateModeNotifier {
  _FixedUiStateModeNotifier(this._initial);
  final UiStateMode _initial;

  @override
  UiStateMode build() => _initial;
}
