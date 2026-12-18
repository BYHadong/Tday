import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/platform/platform.dart';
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
}
