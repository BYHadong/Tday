import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/app/tday_shell.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/navigation/navigation.dart';
import 'package:tday/core/platform/cloud_backup/cloud_backup_target.dart';
import 'package:tday/core/platform/cloud_endpoints.dart';
import 'package:tday/core/platform/cloud_llm_client.dart';
import 'package:tday/core/platform/local_backup_service.dart';
import 'package:tday/core/platform/local_backup_service_io.dart';
import 'package:tday/features/cloud_backup/presentation/cloud_backup_dialogs.dart';
import 'package:tday/features/integrations/data/integration_settings.dart';
import 'package:tday/features/integrations/presentation/integrations_app_detail_view.dart';
import 'package:tday/features/timeline/presentation/timeline_widgets.dart';
import 'package:tday/theme/tday_theme.dart';

void main() {
  group('Phase 4-3: canUseLlm gating', () {
    const localOnlyConfig = LlmConfig();
    final cloudReadyConfig = LlmConfig(
      isLocalOnly: false,
      hasApiKey: true,
      cloudProvider: 'openai',
      cloudModel: 'gpt-4o-mini',
      cloudConsentAtUtc: DateTime.utc(2026, 1, 1),
    );

    test('allows desktop even without cloud BYOK', () {
      expect(canUseLlm(localOnlyConfig, isDesktopPlatform: true), isTrue);
      expect(canUseLlm(cloudReadyConfig, isDesktopPlatform: true), isTrue);
    });

    test('blocks mobile until BYOK cloud API is ready', () {
      expect(canUseLlm(localOnlyConfig, isDesktopPlatform: false), isFalse);
      expect(
        canUseLlm(
          localOnlyConfig.copyWith(isLocalOnly: false, hasApiKey: true),
          isDesktopPlatform: false,
        ),
        isFalse,
      );
      expect(canUseLlm(cloudReadyConfig, isDesktopPlatform: false), isTrue);
    });
  });

  group('Phase 4-1: Unlimited snapshot retention (0 = 무제한)', () {
    test('AppSettings defaults backupRetainCount to 0', () {
      expect(const AppSettings().backupRetainCount, 0);
      expect(AppSettings.fromJson(const {}).backupRetainCount, 0);
    });

    test(
      'IoLocalBackupService keeps all snapshots when retainCount is 0',
      () async {
        final tmpDir = await Directory.systemTemp.createTemp(
          'tday_retain_test_',
        );
        addTearDown(() async {
          if (await tmpDir.exists()) {
            await tmpDir.delete(recursive: true);
          }
        });

        var tick = DateTime.utc(2026, 1, 1, 0, 0, 0);
        final service = IoLocalBackupService(
          nowUtc: () {
            final current = tick;
            tick = tick.add(const Duration(seconds: 1));
            return current;
          },
        );

        for (var i = 0; i < 4; i++) {
          await service.exportSnapshot(
            backupDirPath: tmpDir.path,
            data: {'index': i},
            passphrase: 'strong-passphrase-123',
            retainCount: 0,
          );
        }

        final listed = await service.listSnapshots(tmpDir.path);
        expect(listed.length, 4);
      },
    );
  });

  group('Phase 4-3: HttpCloudLlmClient JSON mode payloads', () {
    const testEndpoints = CloudEndpoints.production();

    test('OpenAI sends response_format json_object', () async {
      Map<String, Object?>? capturedBody;
      final client = HttpCloudLlmClient(
        endpoints: testEndpoints,
        httpClient: MockClient((req) async {
          capturedBody = jsonDecode(req.body) as Map<String, Object?>;
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': '{"blocks":[]}'},
                },
              ],
            }),
            200,
          );
        }),
      );

      final result = await client.generateText(
        provider: CloudLlmProvider.openai,
        apiKey: 'sk-test',
        model: 'gpt-4o-mini',
        systemPrompt: 'sys',
        userPrompt: 'usr',
        temperature: 0.15,
        jsonMode: true,
      );

      expect(result, '{"blocks":[]}');
      expect(capturedBody?['response_format'], {'type': 'json_object'});
      expect(capturedBody?['temperature'], 0.15);
    });

    test('Gemini sends responseMimeType application/json', () async {
      Map<String, Object?>? capturedBody;
      final client = HttpCloudLlmClient(
        endpoints: testEndpoints,
        httpClient: MockClient((req) async {
          capturedBody = jsonDecode(req.body) as Map<String, Object?>;
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {'text': '{"blocks":[]}'},
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }),
      );

      final result = await client.generateText(
        provider: CloudLlmProvider.gemini,
        apiKey: 'gem-test',
        model: 'gemini-2.5-flash',
        systemPrompt: 'sys',
        userPrompt: 'usr',
        temperature: 0.15,
        jsonMode: true,
      );

      expect(result, '{"blocks":[]}');
      final genCfg = capturedBody?['generationConfig'] as Map<String, Object?>?;
      expect(genCfg?['responseMimeType'], 'application/json');
    });

    test(
      'Anthropic enforces strict JSON instruction and strips fences',
      () async {
        Map<String, Object?>? capturedBody;
        final client = HttpCloudLlmClient(
          endpoints: testEndpoints,
          httpClient: MockClient((req) async {
            capturedBody = jsonDecode(req.body) as Map<String, Object?>;
            return http.Response(
              jsonEncode({
                'content': [
                  {'text': '```json\n{"blocks":[]}\n```'},
                ],
              }),
              200,
            );
          }),
        );

        final result = await client.generateText(
          provider: CloudLlmProvider.anthropic,
          apiKey: 'ant-test',
          model: 'claude-3-5-sonnet-latest',
          systemPrompt: 'sys',
          userPrompt: 'usr',
          jsonMode: true,
        );

        expect(result, '{"blocks":[]}');
        expect((capturedBody?['system'] as String).contains('JSON'), isTrue);
      },
    );
  });

  group('Phase 3-3: Passphrase & Restore dialogs dispose safely', () {
    testWidgets('CloudBackupPassphraseDialog saves and exits cleanly', (
      tester,
    ) async {
      String? savedValue;
      await tester.pumpWidget(
        MaterialApp(
          theme: TdayTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => CloudBackupPassphraseDialog.show(
                  context,
                  onSave: (p) async => savedValue = p,
                ),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'passphrase123');
      await tester.enterText(fields.at(1), 'passphrase123');
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      expect(savedValue, 'passphrase123');
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'ThreeStepRestoreDialog decrypts, confirms, and exits cleanly',
      (tester) async {
        final snap = CloudBackupSnapshot(
          id: 'snap_1',
          name: 'tday-test.tdayenc',
          createdAtUtc: DateTime.utc(2026, 1, 1),
          sizeBytes: 2048,
          targetId: 'google_drive',
        );
        BackupRestorePreview? confirmed;

        await tester.pumpWidget(
          MaterialApp(
            theme: TdayTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    confirmed = await ThreeStepRestoreDialog.show(
                      context,
                      snapshot: snap,
                      onDecryptAndPreview: (_) async => BackupRestorePreview(
                        snapshotId: snap.id,
                        createdAtUtc: snap.createdAtUtc,
                        recordCount: 12,
                        schemaVersion: 1,
                        payload: const {'ok': true},
                      ),
                    );
                  },
                  child: const Text('복원 열기'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('복원 열기'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'passphrase123');
        await tester.tap(find.text('복호화 및 미리보기'));
        await tester.pumpAndSettle();

        expect(find.textContaining('포함된 레코드: 12개'), findsOneWidget);
        await tester.tap(find.text('복원 실행'));
        await tester.pumpAndSettle();

        expect(confirmed?.recordCount, 12);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Phase 3-1 & 3-2: Landscape & Fold 8 zero-overflow checks', () {
    testWidgets('TdayShell NavigationRail has no overflow at 800x360', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 360);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tdayStoreSourceProvider.overrideWithValue(TdayStore(seed: false)),
          ],
          child: MaterialApp(
            theme: TdayTheme.light,
            home: const TdayShell(
              location: TdayRoute.home,
              child: SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('NotificationLinkTray sheet has no overflow at 768x900', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(768, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final payments = List.generate(
        6,
        (i) => PaymentLog(
          id: 'p_$i',
          merchant: '테스트 가맹점 $i',
          amount: 5000 + i * 1000,
          timestampUtc: DateTime.utc(2026, 1, 1, 10 + i),
          categoryId: 'cat_food',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: TdayTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: NotificationLinkTray(
                unlinkedPayments: payments,
                onTapLink: (_) {},
                onAddManualPayment: () {},
                onDismissLink: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('수집된 결제 알림 (6건)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Phase 4-2: Truthful account linking status', () {
    testWidgets(
      'Google Drive shows 미연결 and 계정 연결 when local account is null even if flag is true',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tdayStoreSourceProvider.overrideWithValue(TdayStore(seed: false)),
            ],
            child: MaterialApp(
              theme: TdayTheme.light,
              home: Scaffold(
                body: IntegrationAppDetailView(
                  appId: IntegrationAppId.googleDrive,
                  googleAccount: null,
                  microsoftAccount: null,
                  settings: const IntegrationSettings(
                    googleDriveBackupEnabled: true,
                  ),
                  isBusy: false,
                  onBack: () {},
                  onToggleEnabled: (_) {},
                  onDeleteApp: () {},
                  onGrantMissingScopes: (_) {},
                  onToggleByok: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('미연결'), findsOneWidget);
        expect(find.text('연결됨'), findsNothing);
        expect(find.text('계정 연결'), findsWidgets);
        expect(find.textContaining('로그인 필요'), findsOneWidget);
      },
    );
  });
}
