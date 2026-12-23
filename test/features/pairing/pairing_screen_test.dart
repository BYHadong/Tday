import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/navigation/navigation.dart';
import 'package:tday/core/platform/platform.dart';
import 'package:tday/features/pairing/data/lan_hub_controller.dart';
import 'package:tday/features/pairing/data/lan_providers.dart';
import 'package:tday/features/pairing/presentation/hub_qr_card.dart';
import 'package:tday/features/pairing/presentation/pairing_screen.dart';
import 'package:tday/features/pairing/presentation/pairing_strings.dart';
import 'package:tday/theme/tday_theme.dart';

/// Network-free [LanSyncService] for widget tests.
class _FakeLanService implements LanSyncService {
  _FakeLanService({this.failStart = false, this.syncFailure});

  final bool failStart;
  final LanFailureKind? syncFailure;
  bool _running = false;

  @override
  int get boundPort => _running ? kTdayDefaultLanPort : 0;
  @override
  bool get isRunning => _running;
  @override
  Future<int> startServer({
    int preferredPort = kTdayDefaultLanPort,
    required LanRequestHandler handler,
  }) async {
    if (failStart) {
      throw const LanSyncException('x', kind: LanFailureKind.unreachable);
    }
    _running = true;
    return kTdayDefaultLanPort;
  }

  @override
  Future<void> stopServer() async => _running = false;
  @override
  Future<LanPairGrant> requestPairing({
    required Uri hubUri,
    required LanPairRequest request,
  }) async => const LanPairGrant(hubId: 'h', hubName: 'PC', authToken: 't');
  @override
  Future<Map<String, Object?>> sendSyncPayload({
    required Uri hubUri,
    required String authToken,
    required Map<String, Object?> payload,
  }) async {
    final failure = syncFailure;
    if (failure != null) throw LanSyncException('x', kind: failure);
    return const {};
  }

  @override
  Future<List<String>> findMissingAudioChunks({
    required Uri hubUri,
    required String authToken,
    required List<String> chunkIds,
  }) async => const [];

  @override
  Future<Map<String, Object?>> uploadAudioChunk({
    required Uri hubUri,
    required String authToken,
    required String chunkId,
    required String audioSha256,
    required Map<String, Object?> meta,
    required List<int> bytes,
  }) async => const {};

  @override
  Future<List<String>> listLanAddresses() async => const [
    '192.168.0.12',
    '10.0.0.5',
  ];
  @override
  Future<String> localDeviceName() async => 'DESKTOP-HOME';
  @override
  Future<LanDiagnostics> runDiagnostics({
    int port = kTdayDefaultLanPort,
    Uri? peerUri,
  }) async => const LanDiagnostics(
    isPortAvailable: true,
    apIsolationSuspected: false,
    vpnActive: false,
    firewallBlocked: false,
  );
}

const _pairedHub = PairedDevice(
  id: 'hub1',
  name: 'DESKTOP-HOME',
  platform: 'desktop',
  host: '192.168.0.12',
  port: 42817,
  authToken: 'tok',
  isConnected: true,
);

Future<TdayStore> _pump(
  WidgetTester tester, {
  required LanRole role,
  Size size = const Size(390, 844),
  _FakeLanService? service,
  List<PairedDevice> devices = const [],
  UiStateMode mode = UiStateMode.content,
  bool warning = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = TdayStore(seed: false);
  devices.forEach(store.upsertPairedDevice);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tdayStoreSourceProvider.overrideWithValue(store),
        uiStateModeProvider.overrideWithBuild((ref, notifier) => mode),
        lanRoleProvider.overrideWithValue(role),
        lanSyncServiceProvider.overrideWithValue(service ?? _FakeLanService()),
        collectorBridgeProvider.overrideWithValue(SimulatedCollectorBridge()),
      ],
      child: MaterialApp(
        theme: TdayTheme.light,
        home: PairingScreen(hasNetworkWarning: warning),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

void main() {
  testWidgets('PC shows the pairing QR and code as soon as it opens', (
    tester,
  ) async {
    await _pump(tester, role: LanRole.hub, size: const Size(1440, 900));

    expect(find.text(PairingStrings.hubTitle), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.textContaining(PairingStrings.pairingCode), findsOneWidget);
    expect(find.text('PC 주소: 192.168.0.12:42817'), findsOneWidget);
    expect(find.text(PairingStrings.noDevices), findsOneWidget);

    await tester.tap(find.text('10.0.0.5'));
    await tester.pumpAndSettle();
    expect(find.text('PC 주소: 10.0.0.5:42817'), findsOneWidget);
  });

  testWidgets('PC lists paired phones and can disconnect them', (tester) async {
    final store = await _pump(
      tester,
      role: LanRole.hub,
      devices: const [
        PairedDevice(
          id: 'phone1',
          name: 'Galaxy S25',
          platform: 'android',
          host: '192.168.0.24',
          port: 0,
          authToken: 'tok',
        ),
      ],
    );
    expect(find.text('Galaxy S25'), findsOneWidget);
    await tester.ensureVisible(find.text(PairingStrings.disconnect));
    await tester.tap(find.text(PairingStrings.disconnect));
    await tester.pumpAndSettle();
    expect(store.pairedDevices, isEmpty);
  });

  testWidgets('PC shows a retry message when the hub cannot start', (
    tester,
  ) async {
    await _pump(
      tester,
      role: LanRole.hub,
      service: _FakeLanService(failStart: true),
    );
    expect(find.text(PairingStrings.hubFailed), findsOneWidget);
    expect(find.text(PairingStrings.retry), findsOneWidget);
  });

  testWidgets('phone without a PC shows the scan and manual buttons', (
    tester,
  ) async {
    await _pump(tester, role: LanRole.client);
    expect(find.text(PairingStrings.scanQr), findsOneWidget);
    expect(find.text(PairingStrings.manualEntry), findsOneWidget);

    await tester.tap(find.text(PairingStrings.manualEntry));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '192.168.0.12');
    await tester.enterText(find.byType(TextField).last, '123456');
    await tester.tap(find.text(PairingStrings.connect));
    await tester.pumpAndSettle();
    expect(find.text('PC PC와 연결되었습니다.'), findsOneWidget);
    expect(find.text(PairingStrings.syncNow), findsOneWidget);
  });

  testWidgets('paired phone syncs and reports an offline PC honestly', (
    tester,
  ) async {
    final store = await _pump(
      tester,
      role: LanRole.client,
      service: _FakeLanService(syncFailure: LanFailureKind.unreachable),
      devices: const [_pairedHub],
    );
    expect(find.text('DESKTOP-HOME'), findsOneWidget);
    await tester.tap(find.text(PairingStrings.syncNow));
    await tester.pumpAndSettle();
    expect(
      find.text(PairingStrings.failure(LanFailureKind.unreachable)),
      findsOneWidget,
    );
    expect(store.appSettings.isLanConnected, isFalse);
    expect(find.textContaining(PairingStrings.offline), findsOneWidget);
  });

  testWidgets('diagnostics banner opens the guide; error state renders', (
    tester,
  ) async {
    await _pump(tester, role: LanRole.client, warning: true);
    await tester.tap(find.text(PairingStrings.openGuide));
    await tester.pumpAndSettle();
    expect(find.text(PairingStrings.diagnosticsTitle), findsOneWidget);
    await tester.tap(find.text(PairingStrings.ok));
    await tester.pumpAndSettle();
  });

  testWidgets('error state shows the shared error view', (tester) async {
    await _pump(tester, role: LanRole.client, mode: UiStateMode.error);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
  });

  testWidgets('HubQrCard shows Windows firewall allow button when blocked', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: TdayTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HubQrCard(
                state: const LanHubState(
                  status: LanHubStatus.running,
                  port: kTdayDefaultLanPort,
                  addresses: ['192.168.55.141'],
                  selectedHost: '192.168.55.141',
                  pairingCode: '123456',
                  hubId: 'hub1',
                  hubName: 'DESKTOP-PC',
                  firewallBlocked: true,
                  firewallProfileLabel: 'Private',
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('hub_firewall_warning_card')),
      findsOneWidget,
    );
    expect(find.text(PairingStrings.allowFirewall), findsOneWidget);
    expect(find.textContaining('Private'), findsOneWidget);
  });
}
