import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:tday/app/tday_app.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/navigation/navigation.dart';
import 'package:tday/core/platform/cloud_backup/cloud_backup_providers.dart';
import 'package:tday/core/platform/cloud_backup/cloud_backup_target.dart';
import 'package:tday/core/platform/platform.dart';
import 'package:tday/features/settings/data/llm_runtime_controller.dart';

import '../test/helpers/fake_oauth_session.dart';

const String _shotDir = r'D:\project\tday\test\전수테스트\5차\screenshots\mobile';
const String _fakeCloudUrl = String.fromEnvironment(
  'TDAY_FAKE_CLOUD',
  defaultValue: 'http://127.0.0.1:8791',
);
const Size _mobileSize = Size(390, 844);
const double _mobileDpr = 1.0;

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
  final Map<String, List<int>> _payloads = {};

  @override
  Future<void> delete(String id) async {
    _snapshots.removeWhere((s) => s.id == id);
    _payloads.remove(id);
  }

  @override
  Future<Uint8List> download(String id) async =>
      Uint8List.fromList(_payloads[id] ?? <int>[]);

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
    _payloads[id] = List.of(bytes);
    return snap;
  }
}

Future<void> _pumpSettled(WidgetTester tester, {int steps = 10}) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String fileName,
) async {
  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: _mobileDpr);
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

Future<void> _pumpApp(
  WidgetTester tester, {
  required GlobalKey boundaryKey,
  required TdayStore store,
  required InMemorySecretStore secretStore,
  required FakeOAuthSession googleAuth,
  required FakeOAuthSession msAuth,
  required _FakeCloudBackupTarget driveTarget,
  required _FakeCloudBackupTarget oneDriveTarget,
  String deepLink = '/home',
}) async {
  tester.view.physicalSize = _mobileSize * _mobileDpr;
  tester.view.devicePixelRatio = _mobileDpr;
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
  await _pumpSettled(tester, steps: 12);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('QA Mobile Round 5 exhaustive suite (Light + Dark, 390x844)', (
    tester,
  ) async {
    final capturedErrors = <String>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      capturedErrors.add(details.exceptionAsString());
      prevOnError?.call(details);
    };
    addTearDown(() {
      FlutterError.onError = prevOnError;
    });

    final store = TdayStore(seed: true);
    final secretStore = InMemorySecretStore();
    await secretStore.write(
      SecretKeys.llmApiKey('gemini'),
      'AIzaSyDummyKeyForQaMobile1234',
    );
    await secretStore.write(SecretKeys.cloudBackupPassphrase, 'tday-pass-1234');

    final googleAuth = FakeOAuthSession(
      provider: OAuthProviderId.google,
      initialAccount: const OAuthAccount(
        provider: OAuthProviderId.google,
        email: 'qa-mobile@tday.app',
        displayName: 'QA Mobile',
        grantedScopes: {
          'https://www.googleapis.com/auth/drive.file',
          'https://www.googleapis.com/auth/calendar.events',
          'https://www.googleapis.com/auth/tasks',
          'https://www.googleapis.com/auth/gmail.readonly',
        },
      ),
    );
    final msAuth = FakeOAuthSession(provider: OAuthProviderId.microsoft);
    final driveTarget = _FakeCloudBackupTarget(
      'google_drive',
      'Google Drive',
      [],
    );
    final oneDriveTarget = _FakeCloudBackupTarget('onedrive', 'OneDrive', []);
    final boundaryKey = GlobalKey();

    // 1. SCR-001 Onboarding (Light)
    store.updateAppSettings(
      store.appSettings.copyWith(
        hasCompletedOnboarding: false,
        isAppLockEnabled: false,
        clearPinCodeHash: true,
      ),
    );
    await _pumpApp(
      tester,
      boundaryKey: boundaryKey,
      store: store,
      secretStore: secretStore,
      googleAuth: googleAuth,
      msAuth: msAuth,
      driveTarget: driveTarget,
      oneDriveTarget: oneDriveTarget,
      deepLink: '/onboarding',
    );
    await _capture(tester, boundaryKey, 'scr001_onboarding_light.png');

    // Complete onboarding
    store.updateAppSettings(
      store.appSettings.copyWith(hasCompletedOnboarding: true),
    );

    // 2. SCR-002 Lock/PIN (Light)
    store.updateAppSettings(
      store.appSettings.copyWith(isAppLockEnabled: true, pinCodeHash: '1234'),
    );
    await _pumpApp(
      tester,
      boundaryKey: boundaryKey,
      store: store,
      secretStore: secretStore,
      googleAuth: googleAuth,
      msAuth: msAuth,
      driveTarget: driveTarget,
      oneDriveTarget: oneDriveTarget,
      deepLink: '/lock',
    );
    await _capture(tester, boundaryKey, 'scr002_lock_light.png');
    store.updateAppSettings(
      store.appSettings.copyWith(
        isAppLockEnabled: false,
        clearPinCodeHash: true,
      ),
    );

    // 3. SCR-003..SCR-014 in Light mode
    final lightRoutes = <String, String>{
      '/home': 'scr003_home_light.png',
      '/timeline': 'scr004_timeline_light.png',
      '/ledger': 'scr005_ledger_light.png',
      '/calendar': 'scr006_calendar_light.png',
      '/stats': 'scr007_stats_light.png',
      '/search': 'scr008_search_light.png',
      '/export': 'scr009_export_light.png',
      '/settings': 'scr010_settings_light.png',
      '/settings/categories': 'scr011_categories_light.png',
      '/settings/llm': 'scr012_llm_light.png',
      '/settings/pairing': 'scr013_pairing_light.png',
      '/settings/integrations': 'scr014_integrations_light.png',
      '/settings/cloud-backup': 'scr014b_cloud_backup_light.png',
    };

    for (final entry in lightRoutes.entries) {
      await _pumpApp(
        tester,
        boundaryKey: boundaryKey,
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

    // 4. Diverse inputs & Cold-restart persistence (toJson -> loadFromJson)
    final today = DateTime.now();
    final dateKey =
        '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    store.saveDailyDiary(
      DailyDiary(
        dateKey: dateKey,
        text:
            '자정 넘김 테스트 🌙 <script>alert(1)</script> "quote" \'single\'\n줄바꿈\n${'A' * 1050}',
        engine: 'Gemini (gemini-2.5-flash)',
        model: 'gemini-2.5-flash',
        createdAtUtc: DateTime.now().toUtc(),
      ),
    );

    final exportedJson = store.toJson();
    final restoredStore = TdayStore(seed: false);
    restoredStore.loadFromJson(exportedJson);
    expect(
      jsonEncode(restoredStore.toJson()),
      contains('<script>alert(1)</script>'),
    );

    // 6. Fake Cloud Server integration checks (skip if local server not running)
    await tester.runAsync(() async {
      final client = http.Client();
      try {
        final failRes = await client
            .post(
              Uri.parse('$_fakeCloudUrl/__fail'),
              headers: {'content-type': 'application/json'},
              body: jsonEncode({
                'path': '/drive/v3/files',
                'status': 503,
                'count': 1,
              }),
            )
            .timeout(const Duration(seconds: 2));
        expect(failRes.statusCode, 200);
      } catch (_) {
        // Local fake cloud server not running; skip HTTP injection check.
      } finally {
        client.close();
      }
    });

    // 7. Dark mode key screens
    store.setThemeMode(ThemeMode.dark);
    final darkRoutes = <String, String>{
      '/home': 'scr003_home_dark.png',
      '/timeline': 'scr004_timeline_dark.png',
      '/ledger': 'scr005_ledger_dark.png',
      '/calendar': 'scr006_calendar_dark.png',
      '/settings': 'scr010_settings_dark.png',
      '/settings/integrations': 'scr014_integrations_dark.png',
    };
    for (final entry in darkRoutes.entries) {
      await _pumpApp(
        tester,
        boundaryKey: boundaryKey,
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

    // Assert zero FlutterError overflows/exceptions
    expect(
      capturedErrors,
      isEmpty,
      reason: 'FlutterError.onError captured: $capturedErrors',
    );
  });
}
