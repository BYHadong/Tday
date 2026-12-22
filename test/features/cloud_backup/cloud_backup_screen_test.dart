import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/tday_store.dart';
import 'package:tday/core/data/tday_store_provider.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/platform/oauth/oauth_session.dart';
import 'package:tday/core/widgets/tday_state_view.dart';
import 'package:tday/core/platform/secret_store.dart';
import 'package:tday/features/cloud_backup/presentation/cloud_backup_screen.dart';
import 'package:tday/theme/tday_theme.dart';

import '../../helpers/fake_oauth_session.dart';
import '../../helpers/tday_test_app.dart';

void main() {
  testWidgets('CloudBackupScreen renders content and unconnected state', (
    tester,
  ) async {
    final store = TdayStore();
    final secrets = InMemorySecretStore();
    final google = FakeOAuthSession(provider: OAuthProviderId.google);
    final ms = FakeOAuthSession(provider: OAuthProviderId.microsoft);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tdayStoreSourceProvider.overrideWithValue(store),
          secretStoreProvider.overrideWithValue(secrets),
          googleOAuthSessionProvider.overrideWithValue(google),
          microsoftOAuthSessionProvider.overrideWithValue(ms),
        ],
        child: MaterialApp(
          theme: TdayTheme.light,
          home: const CloudBackupScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('클라우드 백업'), findsOneWidget);
    expect(find.text('백업 암호가 필요합니다'), findsOneWidget);
    expect(find.text('Google Drive'), findsOneWidget);
    expect(find.text('OneDrive'), findsOneWidget);
    expect(find.text('계정 연결'), findsNWidgets(2));
  });

  testWidgets('CloudBackupScreen connects Google Drive directly and updates', (
    tester,
  ) async {
    final store = TdayStore();
    final secrets = InMemorySecretStore();
    final google = FakeOAuthSession(provider: OAuthProviderId.google);
    final ms = FakeOAuthSession(provider: OAuthProviderId.microsoft);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tdayStoreSourceProvider.overrideWithValue(store),
          secretStoreProvider.overrideWithValue(secrets),
          googleOAuthSessionProvider.overrideWithValue(google),
          microsoftOAuthSessionProvider.overrideWithValue(ms),
        ],
        child: MaterialApp(
          theme: TdayTheme.light,
          home: const CloudBackupScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('계정 연결').first);
    await tester.pumpAndSettle();
    expect(find.text('Google Drive 백업 사용 동의'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '동의 및 연결'));
    await tester.pumpAndSettle();

    expect(find.text('연결됨: tester@example.com'), findsOneWidget);
    final acc = await google.currentAccount();
    expect(
      OAuthScopes.hasAllScopes(acc!.grantedScopes, OAuthScopes.googleDrive),
      isTrue,
    );
  });

  testWidgets('CloudBackupScreen renders empty and error states', (
    tester,
  ) async {
    final store = TdayStore();
    await tester.pumpTday(
      MaterialApp(theme: TdayTheme.light, home: const CloudBackupScreen()),
      store: store,
      mode: UiStateMode.empty,
    );
    await tester.pumpAndSettle();
    expect(find.text('연결된 클라우드 백업 대상이 없습니다.'), findsOneWidget);

    await tester.pumpTday(
      MaterialApp(theme: TdayTheme.light, home: const CloudBackupScreen()),
      store: store,
      mode: UiStateMode.error,
    );
    await tester.pumpAndSettle();
    expect(find.byType(TdayStateView), findsOneWidget);
  });

  testWidgets(
    'tapping Google Drive card expands 4 Google services underneath and applies multi-selection',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = TdayStore();
      final secrets = InMemorySecretStore();
      final google = FakeOAuthSession(provider: OAuthProviderId.google);
      await google.signIn(scopes: OAuthScopes.googleBase);
      final ms = FakeOAuthSession(provider: OAuthProviderId.microsoft);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tdayStoreSourceProvider.overrideWithValue(store),
            secretStoreProvider.overrideWithValue(secrets),
            googleOAuthSessionProvider.overrideWithValue(google),
            microsoftOAuthSessionProvider.overrideWithValue(ms),
          ],
          child: MaterialApp(
            theme: TdayTheme.light,
            home: const CloudBackupScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('연결됨: tester@example.com'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('cloud_backup_google_item_calendar')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const ValueKey('cloud_backup_google_expand_trigger')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('cloud_backup_google_item_driveBackup')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('cloud_backup_google_item_calendar')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('cloud_backup_google_item_tasks')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('cloud_backup_google_item_gmailSuggestions')),
        findsOneWidget,
      );

      await tester.tap(find.text('전체 선택'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('cloud_backup_google_item_gmailSuggestions')),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const ValueKey('cloud_backup_google_apply_button')),
      );
      await tester.tap(
        find.byKey(const ValueKey('cloud_backup_google_apply_button')),
      );
      await tester.pumpAndSettle();

      final acc = await google.currentAccount();
      expect(
        OAuthScopes.hasAllScopes(acc!.grantedScopes, OAuthScopes.googleDrive),
        isTrue,
      );
      expect(
        OAuthScopes.hasAllScopes(
          acc.grantedScopes,
          OAuthScopes.googleCalendarEvents,
        ),
        isTrue,
      );
      expect(
        OAuthScopes.hasAllScopes(acc.grantedScopes, OAuthScopes.googleTasks),
        isTrue,
      );
      expect(
        OAuthScopes.hasAllScopes(acc.grantedScopes, OAuthScopes.gmailReadonly),
        isFalse,
      );
    },
  );
}
