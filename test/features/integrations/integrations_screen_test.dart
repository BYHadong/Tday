import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/tday_store.dart';
import 'package:tday/core/data/tday_store_provider.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/navigation/navigation.dart';
import 'package:tday/core/platform/oauth/oauth_session.dart';
import 'package:tday/core/platform/secret_store.dart';
import 'package:tday/features/integrations/presentation/brand_service_icons.dart';
import 'package:tday/features/integrations/presentation/integrations_screen.dart';
import 'package:tday/theme/tday_theme.dart';

import '../../helpers/fake_oauth_session.dart';

void main() {
  testWidgets(
    'IntegrationsScreen hides 연동 항목 선택 and toggles Google Drive via 2-item ⋮ menu (mobile 390x844)',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final google = FakeOAuthSession(provider: OAuthProviderId.google);
      final ms = FakeOAuthSession(provider: OAuthProviderId.microsoft);
      final secretStore = InMemorySecretStore();
      final store = TdayStore(seed: false);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tdayStoreSourceProvider.overrideWithValue(store),
            googleOAuthSessionProvider.overrideWithValue(google),
            microsoftOAuthSessionProvider.overrideWithValue(ms),
            secretStoreProvider.overrideWithValue(secretStore),
          ],
          child: MaterialApp(
            theme: TdayTheme.light,
            home: const IntegrationsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('계정 연동'), findsOneWidget);
      expect(find.text('연동 항목 선택'), findsNothing);
      expect(
        find.byKey(const Key('google_service_dropdown_trigger')),
        findsNothing,
      );
      expect(find.byType(TdayBrandServiceBadge), findsWidgets);

      // Cancelled OAuth login keeps Google Drive disconnected.
      google.nextError = const OAuthException('cancelled', cancelled: true);
      await tester.tap(find.byKey(const Key('integration_menu_googleDrive')));
      await tester.pumpAndSettle();
      expect(find.text('연결'), findsOneWidget);
      expect(find.text('삭제'), findsOneWidget);
      await tester.tap(find.text('연결'));
      await tester.pumpAndSettle();
      expect(find.text('Google Drive 백업 사용 동의'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '동의 및 활성화'));
      await tester.pumpAndSettle();
      expect(await google.currentAccount(), isNull);

      // Retry -> succeeds and grants drive.file scope.
      await tester.tap(find.byKey(const Key('integration_menu_googleDrive')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('연결'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '동의 및 활성화'));
      await tester.pumpAndSettle();

      final acc = await google.currentAccount();
      expect(acc, isNotNull);
      expect(
        OAuthScopes.hasAllScopes(acc!.grantedScopes, OAuthScopes.googleDrive),
        isTrue,
      );
      expect(find.text('연결됨'), findsOneWidget);
    },
  );

  testWidgets(
    'Desktop 1440x900 opens Image-7 Google Drive detail view with unified Cloud Backup settings',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final google = FakeOAuthSession(provider: OAuthProviderId.google);
      final ms = FakeOAuthSession(provider: OAuthProviderId.microsoft);
      final secretStore = InMemorySecretStore();
      final store = TdayStore(seed: false);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tdayStoreSourceProvider.overrideWithValue(store),
            googleOAuthSessionProvider.overrideWithValue(google),
            microsoftOAuthSessionProvider.overrideWithValue(ms),
            secretStoreProvider.overrideWithValue(secretStore),
          ],
          child: MaterialApp(
            theme: TdayTheme.light,
            home: const IntegrationsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Google Workspace'), findsOneWidget);
      expect(find.text('Cloud & AI'), findsOneWidget);
      expect(find.text('연동 항목 선택'), findsNothing);

      // Open Google Drive detail view by tapping the tile.
      await tester.tap(find.byKey(const Key('integration_tile_googleDrive')));
      await tester.pumpAndSettle();

      expect(find.text('연결 상태'), findsOneWidget);
      expect(find.text('설정 및 관리'), findsOneWidget);
      expect(find.text('개요'), findsOneWidget);
      expect(find.text('권한 및 보안'), findsOneWidget);
      expect(find.text('백업 암호가 필요합니다'), findsOneWidget);
      expect(find.text('지금 백업'), findsOneWidget);

      // Switch to Overview tab -> shows Tday Backups folder explanation.
      await tester.tap(find.text('개요'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Tday Backups'), findsWidgets);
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
        child: MaterialApp(
          theme: TdayTheme.light,
          home: const IntegrationsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('기록이 아직 없습니다'), findsOneWidget);
  });

  testWidgets(
    'IntegrationsScreen hides Gemini API and Local AI Engine on mobile/fold (< 1024) and shows them on desktop (>= 1024)',
    (tester) async {
      for (final size in const [Size(390, 844), Size(768, 900)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tdayStoreSourceProvider.overrideWithValue(TdayStore(seed: false)),
              googleOAuthSessionProvider.overrideWithValue(
                FakeOAuthSession(provider: OAuthProviderId.google),
              ),
              microsoftOAuthSessionProvider.overrideWithValue(
                FakeOAuthSession(provider: OAuthProviderId.microsoft),
              ),
              secretStoreProvider.overrideWithValue(InMemorySecretStore()),
            ],
            child: MaterialApp(
              theme: TdayTheme.light,
              home: const IntegrationsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Gemini API'), findsNothing);
        expect(find.text('Local AI Engine'), findsNothing);
      }

      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      await tester.binding.setSurfaceSize(const Size(1440, 900));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tdayStoreSourceProvider.overrideWithValue(TdayStore(seed: false)),
            googleOAuthSessionProvider.overrideWithValue(
              FakeOAuthSession(provider: OAuthProviderId.google),
            ),
            microsoftOAuthSessionProvider.overrideWithValue(
              FakeOAuthSession(provider: OAuthProviderId.microsoft),
            ),
            secretStoreProvider.overrideWithValue(InMemorySecretStore()),
          ],
          child: MaterialApp(
            theme: TdayTheme.light,
            home: const IntegrationsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Gemini API'), findsOneWidget);
      expect(find.text('Local AI Engine'), findsOneWidget);
    },
  );
}

class _FixedUiStateModeNotifier extends UiStateModeNotifier {
  _FixedUiStateModeNotifier(this._initial);
  final UiStateMode _initial;

  @override
  UiStateMode build() => _initial;
}
