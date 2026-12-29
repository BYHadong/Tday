import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/app/tday_app.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/navigation/navigation.dart';
import 'package:tday/core/platform/cloud_backup/cloud_backup_providers.dart';
import 'package:tday/core/platform/cloud_backup/cloud_backup_target.dart';
import 'package:tday/core/platform/platform.dart';
import 'package:tday/features/settings/data/llm_runtime_controller.dart';

import '../test/helpers/fake_oauth_session.dart';

const String _shotDir = String.fromEnvironment(
  'SHOT_DIR',
  defaultValue: r'D:\project\tday\.shots',
);

class _FakeLocalLlmService implements LocalLlmService {
  @override
  Future<HardwareProfile?> detectHardware() async => const HardwareProfile(
    gpuName: 'NVIDIA RTX 4070',
    vramMb: 12288,
    ramMb: 32768,
  );

  @override
  Future<LlmExtractionResult> extractNotificationJson({
    required String notificationText,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  }) async => LlmExtractionResult.fallbackFromNotification(notificationText);

  @override
  Future<String> generateRagAnswer({
    required String query,
    required List<String> retrievedChunks,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  }) async => '로컬 기록 요약 결과입니다.';

  @override
  Future<String> generateStructuredText({
    required String systemPrompt,
    required String userPrompt,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
    bool formatJson = false,
    double temperature = 0.3,
    void Function(int charCount)? onTokenProgress,
  }) async => '{"blocks":[]}';

  @override
  Future<String> generateThreeAxisSummary({
    required List<String> contextItems,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  }) async => '오늘의 3축 요약입니다.';

  @override
  Future<List<String>> listInstalledModels({Uri? endpoint}) async => const [
    'qwen3.5:9b',
    'gemma4:e4b',
  ];

  @override
  Stream<LlmPullProgress> pullModel(String tag, {Uri? endpoint}) async* {}

  @override
  LlmModelRecommendation recommendModelForTier(HardwareTier tier) =>
      recommendLlmModelForTier(tier);
}

class _FakeCloudBackupTarget implements CloudBackupTarget {
  _FakeCloudBackupTarget(this.targetId, this.displayName, this._snapshots);
  @override
  final String targetId;
  @override
  final String displayName;
  final List<CloudBackupSnapshot> _snapshots;

  @override
  Future<void> delete(String id) async {
    _snapshots.removeWhere((s) => s.id == id);
  }

  @override
  Future<Uint8List> download(String id) async => Uint8List(0);

  @override
  Future<List<CloudBackupSnapshot>> list() async => List.of(_snapshots);

  @override
  Future<CloudBackupSnapshot> upload(String name, Uint8List bytes) async {
    final snap = CloudBackupSnapshot(
      id: 'snap-${_snapshots.length + 1}',
      name: name,
      createdAtUtc: DateTime.now().toUtc(),
      sizeBytes: bytes.length,
      targetId: targetId,
    );
    _snapshots.insert(0, snap);
    return snap;
  }
}

String _todayKey() {
  final now = DateTime.now();
  final y = now.year.toString().padLeft(4, '0');
  final m = now.month.toString().padLeft(2, '0');
  final d = now.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

Future<TdayStore> _buildSeededStore() async {
  final store = TdayStore(seed: true);
  store.updateAppSettings(
    store.appSettings.copyWith(
      hasCompletedOnboarding: true,
      isAppLockEnabled: false,
      clearPinCodeHash: true,
    ),
  );
  store.updateLlmConfig(
    store.llmConfig.copyWith(
      provider: 'byok',
      isLocalOnly: false,
      modelName: 'qwen3.5:9b',
      cloudProvider: 'gemini',
      cloudModel: 'gemini-2.5-flash',
      hasApiKey: true,
      cloudConsentAtUtc: DateTime.now().toUtc(),
    ),
  );
  store.saveDailyDiary(
    DailyDiary(
      dateKey: _todayKey(),
      text:
          '오전에는 성수동 카페에서 프로젝트 일정을 정리하고, 점심 이후에는 팀 미팅과 코드 리뷰를 마쳤습니다.\n\n'
          '오늘 총 지출은 카페와 점심 식사를 포함해 21,500원이었으며, 계획한 할 일 3건을 모두 완료했습니다.',
      engine: 'Gemini (gemini-2.5-flash)',
      model: 'gemini-2.5-flash',
      createdAtUtc: DateTime.now().toUtc(),
    ),
  );
  return store;
}

Future<void> _captureScreen(
  WidgetTester tester, {
  required TdayStore store,
  required InMemorySecretStore secretStore,
  required FakeOAuthSession googleAuth,
  required FakeOAuthSession msAuth,
  required _FakeCloudBackupTarget driveTarget,
  required _FakeCloudBackupTarget oneDriveTarget,
  required String deepLink,
  required String fileName,
  required Size logicalSize,
  required double dpr,
  bool openDiarySheet = false,
}) async {
  final boundaryKey = GlobalKey();
  tester.view.physicalSize = logicalSize * dpr;
  tester.view.devicePixelRatio = dpr;

  await tester.pumpWidget(
    RepaintBoundary(
      key: boundaryKey,
      child: ProviderScope(
        overrides: [
          initialDeepLinkProvider.overrideWithValue(deepLink),
          tdayStoreSourceProvider.overrideWithValue(store),
          secretStoreProvider.overrideWithValue(secretStore),
          googleOAuthSessionProvider.overrideWithValue(googleAuth),
          microsoftOAuthSessionProvider.overrideWithValue(msAuth),
          localLlmServiceProvider.overrideWithValue(_FakeLocalLlmService()),
          googleDriveBackupTargetProvider.overrideWithValue(driveTarget),
          oneDriveBackupTargetProvider.overrideWithValue(oneDriveTarget),
        ],
        child: const TdayApp(),
      ),
    ),
  );

  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }

  if (openDiarySheet) {
    final diaryBtn = find.textContaining('일기');
    if (diaryBtn.evaluate().isNotEmpty) {
      await tester.tap(diaryBtn.first);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
    }
  }

  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: dpr);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) {
      throw StateError('Failed to encode $fileName');
    }
    final outDir = Directory(_shotDir);
    if (!outDir.existsSync()) {
      outDir.createSync(recursive: true);
    }
    File('${outDir.path}${Platform.pathSeparator}$fileName')
        .writeAsBytesSync(byteData.buffer.asUint8List());
  });
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('capture site screenshots for desktop and mobile', (
    tester,
  ) async {
    final store = await _buildSeededStore();
    final secretStore = InMemorySecretStore();
    await secretStore.write(
      SecretKeys.llmApiKey('gemini'),
      'AIzaSyDummyKeyForScreenshotsOnly1234',
    );
    await secretStore.write(SecretKeys.cloudBackupPassphrase, 'tday-pass-1234');

    final googleAuth = FakeOAuthSession(
      provider: OAuthProviderId.google,
      initialAccount: const OAuthAccount(
        provider: OAuthProviderId.google,
        email: 'demo@tday.app',
        displayName: 'Tday Demo',
        grantedScopes: {
          'https://www.googleapis.com/auth/drive.file',
          'https://www.googleapis.com/auth/calendar.events',
          'https://www.googleapis.com/auth/tasks',
          'https://www.googleapis.com/auth/gmail.readonly',
        },
      ),
    );
    final msAuth = FakeOAuthSession(
      provider: OAuthProviderId.microsoft,
      initialAccount: const OAuthAccount(
        provider: OAuthProviderId.microsoft,
        email: 'demo@tday.app',
        displayName: 'Tday Demo',
        grantedScopes: {'Files.ReadWrite.AppFolder'},
      ),
    );

    final now = DateTime.now().toUtc();
    final driveTarget = _FakeCloudBackupTarget('google_drive', 'Google Drive', [
      CloudBackupSnapshot(
        id: 'drv-1',
        name: 'tday-desktop-20261220-210000.tdayenc',
        createdAtUtc: now.subtract(const Duration(hours: 2)),
        sizeBytes: 248320,
        targetId: 'google_drive',
      ),
      CloudBackupSnapshot(
        id: 'drv-2',
        name: 'tday-desktop-20261219-210000.tdayenc',
        createdAtUtc: now.subtract(const Duration(days: 1)),
        sizeBytes: 241100,
        targetId: 'google_drive',
      ),
    ]);
    final oneDriveTarget = _FakeCloudBackupTarget('onedrive', 'OneDrive', [
      CloudBackupSnapshot(
        id: 'od-1',
        name: 'tday-desktop-20261220-210000.tdayenc',
        createdAtUtc: now.subtract(const Duration(hours: 2)),
        sizeBytes: 248320,
        targetId: 'onedrive',
      ),
    ]);

    addTearDown(tester.view.reset);

    const viewports = [
      (name: 'desktop', size: Size(1440, 900), dpr: 1.5),
      (name: 'mobile', size: Size(390, 844), dpr: 2.5),
    ];

    const routes = [
      (slug: 'home', link: '#/home', diary: false),
      (slug: 'diary', link: '#/home', diary: true),
      (slug: 'timeline', link: '#/timeline', diary: false),
      (slug: 'ledger', link: '#/ledger', diary: false),
      (slug: 'calendar', link: '#/calendar', diary: false),
      (slug: 'stats', link: '#/stats', diary: false),
      (slug: 'search', link: '#/search', diary: false),
      (slug: 'settings', link: '#/settings', diary: false),
      (slug: 'llm', link: '#/llm', diary: false),
      (slug: 'integrations', link: '#/integrations', diary: false),
      (slug: 'cloud-backup', link: '#/cloud-backup', diary: false),
    ];

    store.setThemeMode(ThemeMode.light);
    for (final vp in viewports) {
      for (final r in routes) {
        await _captureScreen(
          tester,
          store: store,
          secretStore: secretStore,
          googleAuth: googleAuth,
          msAuth: msAuth,
          driveTarget: driveTarget,
          oneDriveTarget: oneDriveTarget,
          deepLink: r.link,
          fileName: '${vp.name}_${r.slug}_light.png',
          logicalSize: vp.size,
          dpr: vp.dpr,
          openDiarySheet: r.diary,
        );
      }
    }

    store.setThemeMode(ThemeMode.dark);
    for (final vp in viewports) {
      for (final r in const [
        (slug: 'home', link: '#/home'),
        (slug: 'calendar', link: '#/calendar'),
        (slug: 'ledger', link: '#/ledger'),
      ]) {
        await _captureScreen(
          tester,
          store: store,
          secretStore: secretStore,
          googleAuth: googleAuth,
          msAuth: msAuth,
          driveTarget: driveTarget,
          oneDriveTarget: oneDriveTarget,
          deepLink: r.link,
          fileName: '${vp.name}_${r.slug}_dark.png',
          logicalSize: vp.size,
          dpr: vp.dpr,
        );
      }
    }
  });
}
