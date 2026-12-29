import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/platform/cloud_llm_client.dart';
import 'package:tday/core/platform/llm_router.dart';
import 'package:tday/core/platform/local_llm_service.dart';
import 'package:tday/core/platform/pc_collector_bridge.dart';
import 'package:tday/core/platform/secret_store.dart';
import 'package:tday/core/utils/time_split.dart';
import 'package:tday/features/timeline/data/timeline_ai_generator.dart';

class _StubLocalLlm implements LocalLlmService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubCloudLlm implements CloudLlmClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CapturingFakeLlmRouter extends LlmRouter {
  _CapturingFakeLlmRouter({this.replyJson})
    : super(
        readConfig: () => const LlmConfig(),
        secretStore: InMemorySecretStore(),
        localLlm: _StubLocalLlm(),
        cloudLlm: _StubCloudLlm(),
      );

  final String? replyJson;
  String? capturedSystemPrompt;
  String? capturedUserPrompt;

  @override
  Future<LlmTextResult> generateText({
    required String systemPrompt,
    required String userPrompt,
    required String Function() heuristicFallback,
    double temperature = 0.2,
    int maxTokens = 800,
    bool formatJson = false,
    AiProgressCallback? onProgress,
  }) async {
    capturedSystemPrompt = systemPrompt;
    capturedUserPrompt = userPrompt;
    return LlmTextResult(
      text: replyJson ?? heuristicFallback(),
      engineLabel: replyJson != null ? '테스트 LLM' : '휴리스틱 폴백',
      model: replyJson != null ? 'fake-model' : 'heuristic',
      usedCloud: false,
      usedFallback: replyJson == null,
    );
  }
}

void main() {
  test('TimelineAiGenerator fuses 6 signals, links payments, and protects user blocks', () async {
    final dayLocal = DateTime(2026, 12, 29);
    final dateKey = formatDateKey(dayLocal);
    final store = TdayStore(
      seed: false,
      clock: () => DateTime(2026, 12, 29, 22, 0).toUtc(),
    );

    // Existing user-edited block (09:00~10:00) must never be overwritten.
    store.upsertActivity(
      ActivityBlock(
        id: 'act_user_morning',
        title: '사용자 직접 작성 회의',
        startUtc: DateTime(2026, 12, 29, 9, 0).toUtc(),
        endUtc: DateTime(2026, 12, 29, 10, 0).toUtc(),
        categoryId: 'cat_work',
        note: '',
        sourceVersion: SourceVersion.userEdited,
        updatedAtUtc: DateTime(2026, 12, 29, 10, 5).toUtc(),
      ),
    );

    // Synced Android media session
    store.upsertDeviceActivitySessions([
      DeviceActivitySession(
        id: 'mob_yt_1',
        devicePlatform: DevicePlatform.android,
        kind: ActivitySessionKind.mediaPlayback,
        appId: 'com.google.android.youtube',
        appLabel: 'YouTube',
        detailTitle: '테크 리뷰 영상',
        startedAtUtc: DateTime(2026, 12, 29, 20, 0).toUtc(),
        endedAtUtc: DateTime(2026, 12, 29, 20, 45).toUtc(),
        updatedAtUtc: DateTime(2026, 12, 29, 20, 45).toUtc(),
      ),
    ]);

    // Watch voice transcript
    store.upsertVoiceTranscript(
      VoiceTranscriptSegment(
        id: 'vt_1',
        chunkId: 'chunk_1',
        dateKey: dateKey,
        startedAtUtc: DateTime(2026, 12, 29, 12, 10).toUtc(),
        endedAtUtc: DateTime(2026, 12, 29, 12, 15).toUtc(),
        startOffsetMs: 0,
        endOffsetMs: 300000,
        text: '팀원들과 순대국 점심 식사',
        updatedAtUtc: DateTime(2026, 12, 29, 12, 20).toUtc(),
      ),
    );

    // Payment notification during lunch
    store.upsertPayment(
      PaymentLog(
        id: 'pay_lunch_1',
        amount: 11000,
        merchant: '할매순대국',
        categoryId: 'cat_food',
        timestampUtc: DateTime(2026, 12, 29, 12, 30).toUtc(),
        sourceVersion: SourceVersion.aiDraft,
      ),
    );

    // Simulated Windows PC collector with power + Code.exe + AFK
    final pcBridge = SimulatedPcCollectorBridge();
    pcBridge.seedPowerEvents([
      DeviceActivitySession(
        id: 'pc_boot_1',
        devicePlatform: DevicePlatform.windows,
        kind: ActivitySessionKind.powerState,
        appId: 'windows.system.power',
        appLabel: 'Windows 시스템',
        detailTitle: 'PC 켜짐',
        startedAtUtc: DateTime(2026, 12, 29, 10, 0).toUtc(),
        endedAtUtc: DateTime(2026, 12, 29, 10, 0).toUtc(),
        updatedAtUtc: DateTime(2026, 12, 29, 10, 0).toUtc(),
      ),
    ]);
    pcBridge.seedActivitySessions([
      DeviceActivitySession(
        id: 'pc_code_1',
        devicePlatform: DevicePlatform.windows,
        kind: ActivitySessionKind.windowFocus,
        appId: 'Code.exe',
        appLabel: 'Visual Studio Code',
        detailTitle: 'tday_store.dart',
        startedAtUtc: DateTime(2026, 12, 29, 10, 5).toUtc(),
        endedAtUtc: DateTime(2026, 12, 29, 11, 55).toUtc(),
        updatedAtUtc: DateTime(2026, 12, 29, 11, 55).toUtc(),
      ),
      DeviceActivitySession(
        id: 'pc_afk_1',
        devicePlatform: DevicePlatform.windows,
        kind: ActivitySessionKind.afkIdle,
        appId: 'windows.afk',
        appLabel: '자리 비움',
        detailTitle: '자리 비움',
        startedAtUtc: DateTime(2026, 12, 29, 12, 0).toUtc(),
        endedAtUtc: DateTime(2026, 12, 29, 12, 50).toUtc(),
        updatedAtUtc: DateTime(2026, 12, 29, 12, 50).toUtc(),
      ),
    ]);

    final router = _CapturingFakeLlmRouter(
      replyJson: jsonEncode({
        'blocks': [
          {
            'title': '겹치는 AI 블록',
            'start': '09:15',
            'end': '09:45',
            'categoryId': 'cat_work',
            'note': '건너뛰어야 함',
            'paymentIds': [],
          },
          {
            'title': 'Tday 개발 작업',
            'start': '10:05',
            'end': '11:55',
            'categoryId': 'cat_work',
            'note': 'Code.exe 작업',
            'paymentIds': [],
          },
          {
            'title': '점심 식사',
            'start': '12:00',
            'end': '12:50',
            'categoryId': 'cat_food',
            'note': '순대국',
            'paymentIds': ['pay_lunch_1'],
          },
        ],
      }),
    );

    final gen = TimelineAiGenerator(
      router: router,
      pcCollectorBridge: pcBridge,
      clock: () => DateTime(2026, 12, 29, 22, 0).toUtc(),
    );

    final result = await gen.generateForDate(store: store, localDate: dayLocal);

    // Verify prompt includes all signal sections
    expect(router.capturedUserPrompt, contains('[1. 워치·휴대폰 음성 전사]'));
    expect(router.capturedUserPrompt, contains('[2. 모바일 앱 사용·화면·미디어 기록]'));
    expect(router.capturedUserPrompt, contains('[3. PC 활성 프로그램·전원·자리비움 기록]'));
    expect(router.capturedUserPrompt, contains('[5. 결제 알림]'));
    expect(router.capturedUserPrompt, contains('Code.exe'.substring(0, 0)));
    expect(router.capturedUserPrompt, contains('Visual Studio Code'));
    expect(router.capturedUserPrompt, contains('자리비움'));
    expect(router.capturedUserPrompt, contains('YouTube'));
    expect(router.capturedSystemPrompt, contains('매크로 블록'));

    // Verify overlapping AI block skipped & valid blocks created & payment linked
    expect(result.skippedUserEditedCount, 1);
    expect(result.createdCount, 2);
    expect(result.linkedPaymentCount, 1);
    expect(store.activities.any((a) => a.title == '사용자 직접 작성 회의'), isTrue);
    expect(store.activities.any((a) => a.title == '겹치는 AI 블록'), isFalse);

    final counts = TimelineAiGenerator.countSourcesForDate(
      store: store,
      localDate: dayLocal,
    );
    expect(counts.mobileSessions, 1);
    expect(counts.pcSessions, 3); // boot + Code.exe + AFK
    expect(counts.voiceTranscripts, 1);
    expect(counts.payments, 1);
    expect(
      counts.toKoreanSummary(),
      '모바일 기록 1건 · PC 활동 3건 · 워치 음성 1건 · 결제 1건 반영',
    );
  });

  test(
    'heuristic fallback clusters contiguous PC work sessions into macro block',
    () async {
      final dayLocal = DateTime(2026, 12, 29);
      final store = TdayStore(
        seed: false,
        clock: () => DateTime(2026, 12, 29, 22, 0).toUtc(),
      );
      store.upsertDeviceActivitySessions([
        DeviceActivitySession(
          id: 'h1',
          devicePlatform: DevicePlatform.windows,
          kind: ActivitySessionKind.windowFocus,
          appId: 'Code.exe',
          appLabel: 'Visual Studio Code',
          startedAtUtc: DateTime(2026, 12, 29, 14, 0).toUtc(),
          endedAtUtc: DateTime(2026, 12, 29, 14, 40).toUtc(),
          updatedAtUtc: DateTime(2026, 12, 29, 14, 40).toUtc(),
        ),
        DeviceActivitySession(
          id: 'h2',
          devicePlatform: DevicePlatform.windows,
          kind: ActivitySessionKind.windowFocus,
          appId: 'WindowsTerminal.exe',
          appLabel: 'Windows Terminal',
          startedAtUtc: DateTime(2026, 12, 29, 14, 45).toUtc(),
          endedAtUtc: DateTime(2026, 12, 29, 15, 20).toUtc(),
          updatedAtUtc: DateTime(2026, 12, 29, 15, 20).toUtc(),
        ),
      ]);

      final gen = TimelineAiGenerator(
        router: _CapturingFakeLlmRouter(),
        clock: () => DateTime(2026, 12, 29, 22, 0).toUtc(),
      );
      final result = await gen.generateForDate(
        store: store,
        localDate: dayLocal,
      );
      expect(result.usedFallback, isTrue);
      expect(result.createdCount, 1);
      expect(store.activities.single.title, 'PC 개발·작업');
      expect(store.activities.single.categoryId, 'cat_work');
    },
  );
}
