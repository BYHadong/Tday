import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/navigation/navigation.dart';
import 'package:tday/core/platform/platform.dart';
import 'package:tday/features/settings/data/llm_runtime_controller.dart';
import 'package:tday/features/settings/presentation/llm_settings_screen.dart';
import 'package:tday/features/settings/presentation/llm_strings.dart';
import 'package:tday/theme/tday_theme.dart';

/// Ollama stand-in: [running] decides whether it answers.
class _FakeOllama implements LocalLlmService {
  _FakeOllama({this.running = true, List<String>? installed})
    : installed = installed ?? ['gemma4:e4b'];

  final bool running;
  final List<String> installed;
  final StreamController<LlmPullProgress> pull = StreamController();

  @override
  Future<List<String>> listInstalledModels({Uri? endpoint}) async {
    if (!running) throw const LocalLlmException('down');
    return List.of(installed);
  }

  @override
  Stream<LlmPullProgress> pullModel(String tag, {Uri? endpoint}) => pull.stream;

  @override
  Future<HardwareProfile?> detectHardware() async => const HardwareProfile(
    gpuName: 'NVIDIA GeForce RTX 4060',
    vramMb: 8188,
    ramMb: 32768,
  );

  @override
  Future<LlmExtractionResult> extractNotificationJson({
    required String notificationText,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  }) async => const LlmExtractionResult(
    merchant: '스타벅스 강남점',
    amountMinor: 6500,
    currencyCode: 'KRW',
    category: '카페',
    isCancellation: false,
    confidence: 0.92,
    needsUserReview: false,
  );

  @override
  LlmModelRecommendation recommendModelForTier(HardwareTier tier) =>
      recommendLlmModelForTier(tier);
  @override
  Future<String> generateThreeAxisSummary({
    required List<String> contextItems,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  }) async => '';
  @override
  Future<String> generateRagAnswer({
    required String query,
    required List<String> retrievedChunks,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  }) async => '';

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
  }) async => '';
}

Future<TdayStore> _pump(WidgetTester tester, _FakeOllama ollama) async {
  tester.view.physicalSize = const Size(1440, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = TdayStore(seed: false);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tdayStoreSourceProvider.overrideWithValue(store),
        uiStateModeProvider.overrideWithBuild(
          (ref, notifier) => UiStateMode.content,
        ),
        localLlmServiceProvider.overrideWithValue(ollama),
      ],
      child: MaterialApp(
        theme: TdayTheme.light,
        home: const LlmSettingsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

void main() {
  testWidgets('shows detected hardware and the live Ollama model list', (
    tester,
  ) async {
    await _pump(tester, _FakeOllama());
    expect(find.textContaining('RTX 4060'), findsOneWidget);
    expect(find.textContaining('VRAM 8GB'), findsOneWidget);
    expect(
      find.textContaining(LlmStrings.tierName(HardwareTier.midGpu)),
      findsOneWidget,
    );
    expect(find.text(LlmStrings.connected(1)), findsOneWidget);
    expect(find.text(LlmStrings.recommendedBadge), findsNWidgets(2));
  });

  testWidgets('activating an installed model and testing extraction', (
    tester,
  ) async {
    final store = await _pump(tester, _FakeOllama());
    await tester.tap(find.text(LlmStrings.activate));
    await tester.pumpAndSettle();
    expect(store.llmConfig.modelName, 'gemma4:e4b');

    await tester.tap(find.text(LlmStrings.testExtraction));
    await tester.pumpAndSettle();
    expect(find.textContaining('스타벅스 강남점 · 6500원'), findsOneWidget);
  });

  testWidgets('installing a model shows real download progress', (
    tester,
  ) async {
    final ollama = _FakeOllama();
    await _pump(tester, ollama);
    await tester.tap(find.text(LlmStrings.install).first);
    await tester.pump();
    ollama.pull.add(
      const LlmPullProgress(status: 'pulling', completed: 50, total: 200),
    );
    await tester.pump();
    expect(find.text('${LlmStrings.installing} 25%'), findsOneWidget);

    ollama.installed.add('gemma4:e2b');
    ollama.pull.add(const LlmPullProgress(status: 'success'));
    await ollama.pull.close();
    await tester.pumpAndSettle();
    expect(find.text(LlmStrings.connected(2)), findsOneWidget);
  });

  testWidgets('says plainly when Ollama is not running', (tester) async {
    await _pump(tester, _FakeOllama(running: false));
    expect(find.text(LlmStrings.notRunning), findsOneWidget);
    expect(find.text(LlmStrings.installOllama), findsOneWidget);
    final install = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, LlmStrings.install).first,
    );
    expect(install.onPressed, isNull);
  });

  testWidgets('BYOK provides a model dropdown with preset models', (
    tester,
  ) async {
    final store = await _pump(tester, _FakeOllama());
    await tester.tap(find.text('gpt-4o-mini'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('gpt-4o').last);
    await tester.pumpAndSettle();
    expect(store.llmConfig.cloudModel, 'gpt-4o');
  });

  testWidgets('BYOK needs explicit consent', (tester) async {
    final store = await _pump(tester, _FakeOllama());
    await tester.tap(find.text(LlmStrings.byokTitle));
    await tester.pumpAndSettle();
    expect(find.text(LlmStrings.byokConsentTitle), findsOneWidget);
    await tester.tap(find.text(LlmStrings.byokAgree));
    await tester.pumpAndSettle();
    expect(store.llmConfig.isLocalOnly, isFalse);
  });

  test('hardware tiers follow VRAM, then RAM', () {
    expect(const HardwareProfile(vramMb: 24000).tier, HardwareTier.highGpu);
    expect(const HardwareProfile(vramMb: 8000).tier, HardwareTier.midGpu);
    expect(const HardwareProfile(vramMb: 4000).tier, HardwareTier.lightCpu);
    expect(const HardwareProfile(ramMb: 32768).tier, HardwareTier.midGpu);
    expect(const HardwareProfile(ramMb: 8192).tier, HardwareTier.lightCpu);
  });

  test('Ollama tags match with or without :latest', () {
    expect(ollamaTagMatches('qwen3.5:9b', 'qwen3.5:9b'), isTrue);
    expect(ollamaTagMatches('llama3', 'llama3:latest'), isTrue);
    expect(ollamaTagMatches('qwen3.5:4b', 'qwen3.5:9b'), isFalse);
  });
}
