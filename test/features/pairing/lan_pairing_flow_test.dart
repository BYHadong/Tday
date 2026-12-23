import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/platform/platform.dart';
import 'package:tday/features/integrations/data/integration_settings.dart';
import 'package:tday/features/pairing/data/lan_client_controller.dart';
import 'package:tday/features/pairing/data/lan_hub_controller.dart';
import 'package:tday/features/pairing/data/lan_providers.dart';
import 'package:tday/features/pairing/domain/pairing_secrets.dart';

/// Real HTTP on loopback, but on an OS-assigned port and a fixed address so
/// the test never collides with a running Tday hub.
class _LoopbackLanService implements LanSyncService {
  _LoopbackLanService(this.name);

  final String name;
  final LanSyncService _inner = createLanSyncService();

  @override
  int get boundPort => _inner.boundPort;
  @override
  bool get isRunning => _inner.isRunning;
  @override
  Future<int> startServer({
    int preferredPort = kTdayDefaultLanPort,
    required LanRequestHandler handler,
  }) => _inner.startServer(preferredPort: 0, handler: handler);
  @override
  Future<void> stopServer() => _inner.stopServer();
  @override
  Future<LanPairGrant> requestPairing({
    required Uri hubUri,
    required LanPairRequest request,
  }) => _inner.requestPairing(hubUri: hubUri, request: request);
  @override
  Future<Map<String, Object?>> sendSyncPayload({
    required Uri hubUri,
    required String authToken,
    required Map<String, Object?> payload,
  }) => _inner.sendSyncPayload(
    hubUri: hubUri,
    authToken: authToken,
    payload: payload,
  );
  @override
  Future<List<String>> findMissingAudioChunks({
    required Uri hubUri,
    required String authToken,
    required List<String> chunkIds,
  }) => _inner.findMissingAudioChunks(
    hubUri: hubUri,
    authToken: authToken,
    chunkIds: chunkIds,
  );
  @override
  Future<Map<String, Object?>> uploadAudioChunk({
    required Uri hubUri,
    required String authToken,
    required String chunkId,
    required String audioSha256,
    required Map<String, Object?> meta,
    required List<int> bytes,
  }) => _inner.uploadAudioChunk(
    hubUri: hubUri,
    authToken: authToken,
    chunkId: chunkId,
    audioSha256: audioSha256,
    meta: meta,
    bytes: bytes,
  );
  @override
  Future<List<String>> listLanAddresses() async => const ['127.0.0.1'];
  @override
  Future<String> localDeviceName() async => name;
  @override
  Future<LanDiagnostics> runDiagnostics({
    int port = kTdayDefaultLanPort,
    Uri? peerUri,
  }) => _inner.runDiagnostics(port: port, peerUri: peerUri);
}

ProviderContainer _container(TdayStore store, String name, int seed) {
  final container = ProviderContainer(
    overrides: [
      tdayStoreSourceProvider.overrideWithValue(store),
      lanSyncServiceProvider.overrideWithValue(_LoopbackLanService(name)),
      pairingSecretsProvider.overrideWithValue(
        PairingSecrets(random: Random(seed)),
      ),
      lanClockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 18, 9)),
      collectorBridgeProvider.overrideWithValue(SimulatedCollectorBridge()),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  late TdayStore pcStore;
  late TdayStore phoneStore;
  late ProviderContainer pc;
  late ProviderContainer phone;

  setUp(() async {
    pcStore = TdayStore(seed: false);
    phoneStore = TdayStore(seed: false);
    pc = _container(pcStore, 'DESKTOP-HOME', 1);
    phone = _container(phoneStore, 'Galaxy S25', 2);
    await pc.read(lanHubProvider.notifier).start();
    addTearDown(() => pc.read(lanSyncServiceProvider).stopServer());
  });

  LanPairingPayload qrOnPcScreen() {
    final payload = pc.read(lanHubProvider).pairingPayload;
    expect(payload, isNotNull, reason: 'the PC shows a QR once running');
    // What the phone's camera reads back from the QR image.
    return LanPairingPayload.decodeQr(payload!.encodeQr());
  }

  test('the PC hub starts and shows a QR immediately', () {
    final state = pc.read(lanHubProvider);
    expect(state.status, LanHubStatus.running);
    expect(state.port, greaterThan(0));
    expect(state.pairingCode, hasLength(LanProtocol.pairingCodeLength));
    expect(state.hubName, 'DESKTOP-HOME');
    expect(pcStore.appSettings.localDeviceId, isNotEmpty);
  });

  test('scanning the QR pairs both devices with a shared token', () async {
    final codeBefore = pc.read(lanHubProvider).pairingCode;
    final outcome = await phone
        .read(lanClientProvider.notifier)
        .pair(qrOnPcScreen());

    expect(outcome, isA<LanPaired>());
    final hub = phone.read(lanClientProvider.notifier).pairedHub;
    expect(hub, isNotNull);
    expect(hub!.name, 'DESKTOP-HOME');
    final phoneEntry = pcStore.pairedDevices.single;
    expect(phoneEntry.name, 'Galaxy S25');
    expect(phoneEntry.authToken, hub.authToken);
    expect(
      pc.read(lanHubProvider).pairingCode,
      isNot(codeBefore),
      reason: 'a code is single-use',
    );
  });

  test('sync sends phone data to the PC and brings PC data back', () async {
    await phone.read(lanClientProvider.notifier).pair(qrOnPcScreen());
    phoneStore.upsertTodo(
      const TodoSchedule(id: 'todo_phone', title: '폰 할일', type: TodoType.todo),
    );
    pcStore.upsertTodo(
      const TodoSchedule(id: 'todo_pc', title: 'PC 할일', type: TodoType.todo),
    );

    final outcome = await phone.read(lanClientProvider.notifier).syncNow();

    expect(outcome, isA<LanSynced>());
    expect(pcStore.todos.map((t) => t.id), contains('todo_phone'));
    expect(phoneStore.todos.map((t) => t.id), contains('todo_pc'));
    expect(phoneStore.appSettings.isLanConnected, isTrue);
    expect(
      phone.read(lanClientProvider.notifier).pairedHub!.lastSyncedAtUtc,
      DateTime.utc(2026, 12, 18, 9),
    );
    expect(pcStore.pairedDevices.single.lastSyncedAtUtc, isNotNull);
    expect(pcStore.appSettings.isLanConnected, isTrue);
  });

  test('a wrong code is rejected and nothing is paired', () async {
    final real = qrOnPcScreen();
    final wrongCode = real.pairingCode == '000000' ? '111111' : '000000';
    final outcome = await phone
        .read(lanClientProvider.notifier)
        .pair(
          LanPairingPayload(
            host: real.host,
            port: real.port,
            pairingCode: wrongCode,
            hubId: real.hubId,
            hubName: real.hubName,
          ),
        );

    expect(outcome, isA<LanFailed>());
    expect((outcome as LanFailed).kind, LanFailureKind.pairingRejected);
    expect(pcStore.pairedDevices, isEmpty);
    expect(phone.read(lanClientProvider.notifier).pairedHub, isNull);
  });

  test('a phone unpaired on the PC gets unauthorized on sync', () async {
    await phone.read(lanClientProvider.notifier).pair(qrOnPcScreen());
    pcStore.removePairedDevice(pcStore.pairedDevices.single.id);

    final outcome = await phone.read(lanClientProvider.notifier).syncNow();

    expect(outcome, isA<LanFailed>());
    expect((outcome as LanFailed).kind, LanFailureKind.unauthorized);
    expect(phoneStore.appSettings.isLanConnected, isFalse);
  });

  test('sync without a paired PC reports that no hub is paired', () async {
    final outcome = await phone.read(lanClientProvider.notifier).syncNow();
    expect(outcome, isA<LanNoHub>());
  });

  test('bidirectional sync propagates ledger, calendar, timeline, tombstones, and integration settings', () async {
    await phone.read(lanClientProvider.notifier).pair(qrOnPcScreen());

    // Seed PC data: category, subscription, budget, known calendar + alias,
    // diary, routine, todo/event, and IntegrationSettings.
    final ts = DateTime.utc(2026, 12, 20, 10);
    pcStore.upsertCategory(
      const Category(
        id: 'cat_custom',
        name: 'PC커스텀',
        type: CategoryType.expense,
        tone: TdayTone.sky,
      ),
    );
    pcStore.upsertSubscription(
      Subscription(
        id: 'sub_pc',
        name: 'PC구독',
        amount: 12000,
        billingDay: 15,
        categoryId: 'cat_custom',
        nextBillingDateUtc: DateTime.utc(2027, 1, 15),
        updatedAtUtc: ts,
      ),
    );
    pcStore.upsertBudget(
      Budget(
        id: 'bud_pc',
        categoryId: 'cat_custom',
        monthKey: '2026-12',
        limitAmount: 300000,
        updatedAtUtc: ts,
      ),
    );
    pcStore.upsertKnownGoogleCalendar(
      const GoogleCalendarInfo(
        id: 'cal_work@group.calendar.google.com',
        summary: '회사일정',
        backgroundColor: '#0F9D58',
      ),
    );
    pcStore.setSelectedGoogleCalendarIds(const {
      'cal_work@group.calendar.google.com',
    }, purgeUnselected: false);
    pcStore.upsertTodo(
      TodoSchedule(
        id: 'todo_cal_pc',
        title: 'PC 회의',
        type: TodoType.schedule,
        dueAtUtc: DateTime.utc(2026, 12, 23, 2),
        endAtUtc: DateTime.utc(2026, 12, 23, 3),
        externalCalendarId: 'cal_work@group.calendar.google.com',
        updatedAtUtc: ts,
      ),
    );
    pcStore.upsertRoutineTemplate(
      RoutineTemplate(
        id: 'rt_pc',
        title: '아침 스트레칭',
        categoryId: 'cat_custom',
        defaultDurationMinutes: 15,
        updatedAtUtc: ts,
      ),
    );
    pcStore.saveDailyDiary(
      DailyDiary(
        dateKey: '2026-12-23',
        text: 'PC에서 쓴 일기',
        engine: 'manual',
        model: 'manual',
        createdAtUtc: ts,
        isUserEdited: true,
      ),
    );
    await pc
        .read(integrationSettingsProvider.notifier)
        .setGoogleCalendarEnabled(true);

    // Seed Phone data: payment, activity, quickNote, habitLog, reminder.
    phoneStore.upsertPayment(
      PaymentLog(
        id: 'pay_phone',
        timestampUtc: ts,
        amount: 9500,
        merchant: '폰 점심',
        categoryId: 'cat_custom',
        updatedAtUtc: ts,
      ),
    );
    phoneStore.upsertActivity(
      ActivityBlock(
        id: 'act_phone',
        title: '모바일 타임라인',
        startUtc: DateTime.utc(2026, 12, 23, 4),
        endUtc: DateTime.utc(2026, 12, 23, 5),
        categoryId: 'cat_custom',
        updatedAtUtc: ts,
      ),
    );
    phoneStore.addQuickNote('모바일 메모');
    final habitDate = DateTime(2026, 12, 23);
    phoneStore.toggleHabitForDate('rt_pc', habitDate);
    phoneStore.setReminderEnabled('todo_cal_pc', true);

    final outcome = await phone.read(lanClientProvider.notifier).syncNow();
    expect(outcome, isA<LanSynced>());

    // Phone received PC items & integration settings.
    expect(phoneStore.categories.any((c) => c.id == 'cat_custom'), isTrue);
    expect(phoneStore.subscriptions.any((s) => s.id == 'sub_pc'), isTrue);
    expect(phoneStore.budgets.any((b) => b.id == 'bud_pc'), isTrue);
    expect(
      phoneStore.knownGoogleCalendars
          .firstWhere((c) => c.id == 'cal_work@group.calendar.google.com')
          .summary,
      '회사일정',
    );
    expect(
      phoneStore.selectedGoogleCalendarIds,
      contains('cal_work@group.calendar.google.com'),
    );
    expect(phoneStore.todos.any((t) => t.id == 'todo_cal_pc'), isTrue);
    expect(phoneStore.routineTemplates.any((r) => r.id == 'rt_pc'), isTrue);
    expect(phoneStore.diaryForDate('2026-12-23')?.text, 'PC에서 쓴 일기');
    expect(
      phone.read(integrationSettingsProvider).googleCalendarEnabled,
      isTrue,
    );

    // PC received Phone items.
    expect(pcStore.payments.any((p) => p.id == 'pay_phone'), isTrue);
    expect(pcStore.activities.any((a) => a.id == 'act_phone'), isTrue);
    expect(pcStore.quickNotes.any((q) => q.content == '모바일 메모'), isTrue);
    expect(pcStore.isHabitCompletedOn('rt_pc', habitDate), isTrue);
    expect(pcStore.reminderOverrides['todo_cal_pc'], isTrue);

    // Untoggle habit + delete diary on Phone -> tombstones propagate to PC.
    phoneStore.toggleHabitForDate('rt_pc', habitDate);
    phoneStore.deleteDailyDiary('2026-12-23');
    await phone.read(lanClientProvider.notifier).syncNow();
    expect(pcStore.isHabitCompletedOn('rt_pc', habitDate), isFalse);
    expect(pcStore.diaryForDate('2026-12-23'), isNull);

    // DebtLoanRecord bidirectional sync + tombstone propagation.
    pcStore.upsertDebtLoan(
      DebtLoanRecord(
        id: 'debt_pc_1',
        kind: DebtLoanKind.receivable,
        counterparty: '민수',
        title: 'PC 대여',
        amount: 50000,
        createdAtUtc: ts,
      ),
    );
    phoneStore.upsertDebtLoan(
      DebtLoanRecord(
        id: 'debt_phone_1',
        kind: DebtLoanKind.payable,
        counterparty: '레기',
        title: '모바일 차용',
        amount: 150000,
        createdAtUtc: ts,
      ),
    );
    await phone.read(lanClientProvider.notifier).syncNow();
    expect(phoneStore.debtLoans.any((d) => d.id == 'debt_pc_1'), isTrue);
    expect(pcStore.debtLoans.any((d) => d.id == 'debt_phone_1'), isTrue);

    phoneStore.deleteDebtLoan('debt_pc_1');
    await phone.read(lanClientProvider.notifier).syncNow();
    expect(pcStore.debtLoans.any((d) => d.id == 'debt_pc_1'), isFalse);
  });
}
