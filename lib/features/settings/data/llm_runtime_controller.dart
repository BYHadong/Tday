import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/data.dart';
import '../../../core/platform/platform.dart';

/// Local LLM client (Ollama). Tests override it with a fake.
final localLlmServiceProvider = Provider<LocalLlmService>(
  (ref) => createLocalLlmService(),
);

/// Whether the local Ollama runtime answers.
enum OllamaConnection { checking, connected, notRunning }

/// What the LLM settings screen (SCR-012) shows about the local runtime.
class LlmRuntimeState {
  const LlmRuntimeState({
    this.connection = OllamaConnection.checking,
    this.installed = const [],
    this.isHardwareChecked = false,
    this.hardware,
    this.pulls = const {},
    this.pullErrors = const {},
    this.testResult,
  });

  final OllamaConnection connection;
  final List<String> installed;
  final bool isHardwareChecked;
  final HardwareProfile? hardware;

  /// Running downloads: tag -> progress (0..1, or `null` when unknown).
  final Map<String, double?> pulls;
  final Set<String> pullErrors;
  final String? testResult;

  bool isInstalled(String tag) =>
      installed.any((name) => ollamaTagMatches(name, tag));

  LlmRuntimeState copyWith({
    OllamaConnection? connection,
    List<String>? installed,
    bool? isHardwareChecked,
    HardwareProfile? hardware,
    Map<String, double?>? pulls,
    Set<String>? pullErrors,
    String? testResult,
  }) {
    return LlmRuntimeState(
      connection: connection ?? this.connection,
      installed: installed ?? this.installed,
      isHardwareChecked: isHardwareChecked ?? this.isHardwareChecked,
      hardware: hardware ?? this.hardware,
      pulls: pulls ?? this.pulls,
      pullErrors: pullErrors ?? this.pullErrors,
      testResult: testResult ?? this.testResult,
    );
  }
}

/// Checks the local Ollama runtime, detects hardware, installs models and
/// runs a test extraction, with real results only.
class LlmRuntimeController extends Notifier<LlmRuntimeState> {
  LocalLlmService get _llm => ref.read(localLlmServiceProvider);

  static const String _sampleNotification = '스타벅스 강남점 6,500원 일시불 승인';

  @override
  LlmRuntimeState build() => const LlmRuntimeState();

  /// Re-checks the Ollama connection and the installed model list.
  Future<void> refresh() async {
    state = state.copyWith(connection: OllamaConnection.checking);
    try {
      final models = await _llm.listInstalledModels();
      state = state.copyWith(
        connection: OllamaConnection.connected,
        installed: models,
      );
    } on LocalLlmException {
      state = state.copyWith(
        connection: OllamaConnection.notRunning,
        installed: const [],
      );
    }
  }

  /// Detects GPU/VRAM/RAM once.
  Future<void> detectHardware() async {
    if (state.isHardwareChecked) return;
    final profile = await _llm.detectHardware();
    state = LlmRuntimeState(
      connection: state.connection,
      installed: state.installed,
      isHardwareChecked: true,
      hardware: profile,
      pulls: state.pulls,
      pullErrors: state.pullErrors,
      testResult: state.testResult,
    );
  }

  /// Downloads [tag] through Ollama, updating progress as it arrives.
  Future<void> install(String tag) async {
    if (state.pulls.containsKey(tag)) return;
    state = state.copyWith(
      pulls: {...state.pulls, tag: null},
      pullErrors: {...state.pullErrors}..remove(tag),
    );
    var failed = false;
    try {
      await for (final p in _llm.pullModel(tag)) {
        state = state.copyWith(pulls: {...state.pulls, tag: p.fraction});
      }
    } on LocalLlmException {
      failed = true;
    }
    state = state.copyWith(
      pulls: {...state.pulls}..remove(tag),
      pullErrors: failed ? {...state.pullErrors, tag} : state.pullErrors,
    );
    await refresh();
  }

  /// Makes [tag] the model Tday uses for extraction and summaries.
  void activate(String tag) {
    final store = ref.read(tdayStoreProvider);
    store.updateLlmConfig(store.llmConfig.copyWith(modelName: tag));
  }

  /// Runs one real extraction on a sample payment notification.
  Future<void> runTestExtraction() async {
    final model = ref.read(tdayStoreProvider).llmConfig.modelName;
    try {
      final r = await _llm.extractNotificationJson(
        notificationText: _sampleNotification,
        model: model,
      );
      state = state.copyWith(
        testResult:
            '${r.merchant} · ${r.amountMinor}원 · ${r.category} '
            '(신뢰도 ${(r.confidence * 100).round()}%)',
      );
    } on LocalLlmException catch (e) {
      state = state.copyWith(testResult: '추출 실패: ${e.message}');
    }
  }
}

/// See [LlmRuntimeController].
final llmRuntimeProvider =
    NotifierProvider<LlmRuntimeController, LlmRuntimeState>(
      LlmRuntimeController.new,
    );
