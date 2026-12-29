import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:tday/app/tday_app.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/navigation/navigation.dart';
import 'package:tday/core/platform/cloud_backup/cloud_backup_providers.dart';
import 'package:tday/core/platform/cloud_backup/cloud_backup_target.dart';
import 'package:tday/core/platform/platform.dart';
import 'package:tday/features/settings/data/llm_runtime_controller.dart';

import '../test/helpers/fake_oauth_session.dart';

const String _shotDir = r'D:\project\tday\test\전수테스트\5차\screenshots\desktop';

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
  final Map<String, Uint8List> _blobs = {};

  @override
  Future<void> delete(String id) async {
    _snapshots.removeWhere((s) => s.id == id);
    _blobs.remove(id);
  }

  @override
  Future<Uint8List> download(String id) async => _blobs[id] ?? Uint8List(0);

  @override
  Future<List<CloudBackupSnapshot>> list() async => List.of(_snapshots);

  @override
  Future<CloudBackupSnapshot> upload(String name, Uint8List bytes) async {
    final id = 'snap-${_snapshots.length + 1}';
    final snap = CloudBackupSnapshot(
      id: id,
      name: name,
      createdAtUtc: DateTime.now().toUtc(),
      sizeBytes: bytes.length,
      targetId: targetId,
    );
    _snapshots.insert(0, snap);
    _blobs[id] = bytes;
    return snap;
  }
}

Future<void> _pumpFrames(WidgetTester tester, [int count = 8]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String fileName,
) async {
  await _pumpFrames(tester, 4);
  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.0);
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

Future<void> _mountApp(
  WidgetTester tester, {
  required GlobalKey boundaryKey,
  required Size size,
  required TdayStore store,
  required InMemorySecretStore secretStore,
  required FakeOAuthSession googleAuth,
  required FakeOAuthSession msAuth,
  required _FakeCloudBackupTarget driveTarget,
  required _FakeCloudBackupTarget oneDriveTarget,
  String deepLink = '/home',
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;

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
  await _pumpFrames(tester, 10);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Round 5 Desktop & Tablet Exhaustive QA (v0.2.2)', (
    tester,
  ) async {
    final recordedErrors = <String>[];
    final originalOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      recordedErrors.add(details.exceptionAsString());
      originalOnError?.call(details);
    };

    try {
      // 0. Clean vault cold start check (0 demo items, 12 default categories)
      final cleanStore = TdayStore(seed: false);
      expect(cleanStore.activities, isEmpty);
      expect(cleanStore.payments, isEmpty);
      expect(cleanStore.categories.length, 12);

      final store = TdayStore(seed: true);
      final secretStore = InMemorySecretStore();
      await secretStore.write(
        SecretKeys.llmApiKey('gemini'),
        'AIzaSyDummyKeyForQAOnly1234',
      );
      await secretStore.write(
        SecretKeys.cloudBackupPassphrase,
        'tday-pass-1234',
      );

      final googleAuth = FakeOAuthSession(
        provider: OAuthProviderId.google,
        initialAccount: const OAuthAccount(
          provider: OAuthProviderId.google,
          email: 'qa@tday.app',
          displayName: 'QA User',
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
          email: 'qa@tday.app',
          displayName: 'QA User',
          grantedScopes: {'Files.ReadWrite.AppFolder'},
        ),
      );
      final driveTarget = _FakeCloudBackupTarget(
        'google_drive',
        'Google Drive',
        [],
      );
      final oneDriveTarget = _FakeCloudBackupTarget('onedrive', 'OneDrive', []);
      final boundaryKey = GlobalKey();

      // 1. Onboarding (SCR-001) - Desktop Light
      store.updateAppSettings(
        store.appSettings.copyWith(hasCompletedOnboarding: false),
      );
      store.setThemeMode(ThemeMode.light);
      await _mountApp(
        tester,
        boundaryKey: boundaryKey,
        size: const Size(1440, 900),
        store: store,
        secretStore: secretStore,
        googleAuth: googleAuth,
        msAuth: msAuth,
        driveTarget: driveTarget,
        oneDriveTarget: oneDriveTarget,
        deepLink: '/onboarding',
      );
      await _capture(tester, boundaryKey, '01_desktop_light_onboarding.png');

      // Complete onboarding
      store.updateAppSettings(
        store.appSettings.copyWith(hasCompletedOnboarding: true),
      );

      // 2. All core routes in Desktop Light (1440x900)
      final routes = <String, String>{
        '/home': '02_desktop_light_home.png',
        '/timeline': '03_desktop_light_timeline.png',
        '/ledger': '04_desktop_light_ledger.png',
        '/calendar': '05_desktop_light_calendar.png',
        '/stats': '06_desktop_light_stats.png',
        '/ai-search': '07_desktop_light_ai_search.png',
        '/export': '08_desktop_light_export.png',
        '/settings': '09_desktop_light_settings.png',
        '/categories': '10_desktop_light_categories.png',
        '/llm-settings': '11_desktop_light_llm.png',
        '/pairing': '12_desktop_light_pairing.png',
        '/integrations': '13_desktop_light_integrations.png',
        '/cloud-backup': '14_desktop_light_cloud_backup.png',
      };

      for (final entry in routes.entries) {
        await _mountApp(
          tester,
          boundaryKey: boundaryKey,
          size: const Size(1440, 900),
          store: store,
          secretStore: secretStore,
          googleAuth: googleAuth,
          msAuth: msAuth,
          driveTarget: driveTarget,
          oneDriveTarget: oneDriveTarget,
          deepLink: entry.key,
        );
        await _capture(tester, boundaryKey, entry.value);
      }

      // 3. Desktop Dark (1440x900) - key screens
      store.setThemeMode(ThemeMode.dark);
      for (final entry in <String, String>{
        '/home': '15_desktop_dark_home.png',
        '/timeline': '16_desktop_dark_timeline.png',
        '/ledger': '17_desktop_dark_ledger.png',
        '/calendar': '18_desktop_dark_calendar.png',
        '/integrations': '19_desktop_dark_integrations.png',
        '/cloud-backup': '20_desktop_dark_cloud_backup.png',
      }.entries) {
        await _mountApp(
          tester,
          boundaryKey: boundaryKey,
          size: const Size(1440, 900),
          store: store,
          secretStore: secretStore,
          googleAuth: googleAuth,
          msAuth: msAuth,
          driveTarget: driveTarget,
          oneDriveTarget: oneDriveTarget,
          deepLink: entry.key,
        );
        await _capture(tester, boundaryKey, entry.value);
      }

      // 4. Tablet Light & Dark (834x1194)
      store.setThemeMode(ThemeMode.light);
      await _mountApp(
        tester,
        boundaryKey: boundaryKey,
        size: const Size(834, 1194),
        store: store,
        secretStore: secretStore,
        googleAuth: googleAuth,
        msAuth: msAuth,
        driveTarget: driveTarget,
        oneDriveTarget: oneDriveTarget,
        deepLink: '/home',
      );
      await _capture(tester, boundaryKey, '21_tablet_light_home.png');

      store.setThemeMode(ThemeMode.dark);
      await _mountApp(
        tester,
        boundaryKey: boundaryKey,
        size: const Size(834, 1194),
        store: store,
        secretStore: secretStore,
        googleAuth: googleAuth,
        msAuth: msAuth,
        driveTarget: driveTarget,
        oneDriveTarget: oneDriveTarget,
        deepLink: '/calendar',
      );
      await _capture(tester, boundaryKey, '22_tablet_dark_calendar.png');

      // 4b. Calendar '루틴' tab & Authoring Modal on Desktop Light
      store.setThemeMode(ThemeMode.light);
      await _mountApp(
        tester,
        boundaryKey: boundaryKey,
        size: const Size(1440, 900),
        store: store,
        secretStore: secretStore,
        googleAuth: googleAuth,
        msAuth: msAuth,
        driveTarget: driveTarget,
        oneDriveTarget: oneDriveTarget,
        deepLink: '/calendar',
      );
      final routineTab = find.text('루틴');
      if (routineTab.evaluate().isNotEmpty) {
        await tester.tap(routineTab.first);
        await _pumpFrames(tester, 6);
        await _capture(
          tester,
          boundaryKey,
          '23_desktop_light_calendar_routine.png',
        );
      }

      // 4c. QuickCaptureSheet (Home + button) in Desktop Light & Dark
      await _mountApp(
        tester,
        boundaryKey: boundaryKey,
        size: const Size(1440, 900),
        store: store,
        secretStore: secretStore,
        googleAuth: googleAuth,
        msAuth: msAuth,
        driveTarget: driveTarget,
        oneDriveTarget: oneDriveTarget,
        deepLink: '/home',
      );
      final addIcon = find.byIcon(Icons.add);
      if (addIcon.evaluate().isNotEmpty) {
        await tester.tap(addIcon.first);
        await _pumpFrames(tester, 6);
        await _capture(
          tester,
          boundaryKey,
          '24_desktop_light_quick_capture.png',
        );
      }

      // 5. Cold-restart persistence check
      final jsonStr = jsonEncode(store.toJson());
      final restored = TdayStore();
      restored.loadFromJson(jsonDecode(jsonStr) as Map<String, dynamic>);
      expect(restored.categories, isNotEmpty);
      expect(restored.categories.length, 12);

      // Verify zero FlutterError exceptions / overflows
      expect(
        recordedErrors,
        isEmpty,
        reason: 'FlutterError(s): $recordedErrors',
      );
    } finally {
      FlutterError.onError = originalOnError;
    }
  });
}
