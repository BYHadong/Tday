import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/platform.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';

/// SCR-002: PC-mobile QR pairing, LAN sync status, and network diagnostics.
class PairingScreen extends ConsumerStatefulWidget {
  const PairingScreen({
    super.key,
    this.collectorBridge,
    this.queueCount,
    this.mdnsIp = '192.168.0.12',
    this.dedicatedPort = 42817,
    this.hasNetworkWarning = false,
    this.initialDevices,
    this.lanSyncService,
    this.llmService,
  });
  final CollectorPlatformBridge? collectorBridge;
  final int? queueCount;
  final String mdnsIp;
  final int dedicatedPort;
  final bool hasNetworkWarning;
  final List<PairedDevice>? initialDevices;
  final LanSyncService? lanSyncService;
  final LocalLlmService? llmService;

  @override
  ConsumerState<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends ConsumerState<PairingScreen> {
  TdayStore get _store => ref.read(tdayStoreProvider);

  late int _queueCount = widget.queueCount ?? _store.pendingQueueCount;
  late String _lastSyncedLabel =
      (widget.initialDevices ?? _store.pairedDevices).isEmpty
      ? '동기화 기록 없음'
      : '10분 전';
  bool _isSyncing = false;

  late final CollectorPlatformBridge _bridge =
      widget.collectorBridge ?? SimulatedCollectorBridge();

  Future<void> _syncNow() async {
    final devices = widget.initialDevices ?? _store.pairedDevices;
    if (devices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('연결된 PC 허브가 없습니다. 먼저 기기를 페어링해 주세요.')),
      );
      return;
    }
    setState(() => _isSyncing = true);
    final notifications = await _bridge.drainQueuedNotifications();
    final visits = await _bridge.drainGeofenceVisits();
    _store.ingestRawNotifications(
      notifications.map(
        (n) => RawNotificationItem(
          id: n.id,
          packageName: n.packageName,
          title: n.title,
          body: n.text,
          receivedAtUtc: n.postedAtUtc,
        ),
      ),
    );
    _store.ingestLocationVisits(
      visits.map(
        (v) => LocationVisit(
          id: v.id,
          placeName: v.label,
          latitude: v.latitude,
          longitude: v.longitude,
          arrivedAtUtc: v.arrivedAtUtc,
          departedAtUtc: v.departedAtUtc,
        ),
      ),
    );

    for (final n in _store.rawNotifications.where((n) => !n.isParsed)) {
      final extracted = LlmExtractionResult.fallbackFromNotification(
        '${n.title} ${n.body}',
      );
      if (extracted.amountMinor > 0) {
        final categoryId = _store.categories
            .firstWhere(
              (c) => c.name == extracted.category,
              orElse: () => _store.categories.first,
            )
            .id;
        _store.upsertPayment(
          PaymentLog(
            id: 'pay_notif_${n.id}',
            amount: extracted.amountMinor,
            merchant: extracted.merchant,
            categoryId: categoryId,
            timestampUtc: n.receivedAtUtc,
            isCancelled: extracted.isCancellation,
            sourceVersion: SourceVersion.aiDraft,
            lowConfidenceReview: true,
          ),
        );
      }
    }
    _store.markAllNotificationsParsed();

    await _bridge.clearQueuedNotifications();

    final lan = widget.lanSyncService;
    if (lan != null) {
      final peer = devices.first;
      if (LanHostGuard.isAllowedLanHost(peer.host)) {
        try {
          final reply = await lan.sendSyncPayload(
            peerUri: Uri.parse('http://${peer.host}:${peer.port}'),
            payload: _store.buildSyncPayload(),
          );
          _store.mergeSyncPayload(reply);
        } on Object {
          // Peer offline or unreachable; local queue sync still succeeded.
        }
      }
    }

    _store.updateAppSettings(_store.appSettings.copyWith(isLanConnected: true));
    if (!mounted) return;
    setState(() {
      _isSyncing = false;
      _queueCount = 0;
      _lastSyncedLabel = '방금 전';
    });
  }

  void _showDiagnosticsDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('LAN 연결 진단 가이드'),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('• AP Isolation: 공유기 설정에서 기기 간 통신 차단을 해제하세요.'),
            SizedBox(height: TdaySpace.s8),
            Text('• VPN: 로컬 LAN 동기화 시 VPN을 일시 중지하세요.'),
            SizedBox(height: TdaySpace.s8),
            Text('• 방화벽: 개인 네트워크에서 Tday 전용 포트 42817을 허용하세요.'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('확인'),
          ),
        ],
      ),
    );
  }

  Future<void> _showManualIpDialog() async {
    final controller = TextEditingController();
    String? errorText;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('IP 직접 입력'),
          content: TextField(
            controller: controller,
            decoration: InputDecoration(
              labelText: 'PC IP 주소 (예: 192.168.0.12:42817)',
              errorText: errorText,
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () {
                final input = controller.text.trim();
                if (input.isEmpty) {
                  setDialogState(() => errorText = 'IP 주소 또는 QR URI를 입력하세요.');
                  return;
                }
                String host;
                int port = kTdayDefaultLanPort;
                String deviceName = 'PC 허브';
                String deviceId =
                    'peer_${DateTime.now().millisecondsSinceEpoch}';
                if (input.startsWith('tday://pair')) {
                  try {
                    final parsed = LanPairingPayload.decodeQr(input);
                    host = parsed.host;
                    port = parsed.port;
                    deviceId = parsed.deviceId;
                  } on FormatException {
                    setDialogState(() => errorText = '유효하지 않은 QR 페어링 URI입니다.');
                    return;
                  }
                } else {
                  final parts = input.split(':');
                  host = parts.first.trim();
                  if (parts.length == 2) {
                    final parsedPort = int.tryParse(parts[1].trim());
                    if (parsedPort == null ||
                        parsedPort <= 0 ||
                        parsedPort > 65535) {
                      setDialogState(() => errorText = '유효한 포트 번호를 입력하세요.');
                      return;
                    }
                    port = parsedPort;
                  } else if (parts.length > 2) {
                    setDialogState(() => errorText = '올바른 host:port 형식이 아닙니다.');
                    return;
                  }
                }
                if (!LanHostGuard.isAllowedLanHost(host)) {
                  setDialogState(
                    () => errorText = '로컬 LAN(사설 IP/루프백) 주소만 허용됩니다.',
                  );
                  return;
                }
                _store.upsertPairedDevice(
                  PairedDevice(
                    id: deviceId,
                    name: deviceName,
                    platform: 'desktop',
                    host: host,
                    port: port,
                    lastSyncedAtUtc: DateTime.now().toUtc(),
                    isConnected: true,
                  ),
                );
                Navigator.of(ctx).pop();
              },
              child: const Text('연결'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(tdayStoreProvider);
    final devices = widget.initialDevices ?? store.pairedDevices;
    final isWide = MediaQuery.sizeOf(context).width >= 1024;

    return Scaffold(
      appBar: AppBar(title: const Text('PC 연결 및 동기화')),
      body: TdayStateView(
        mode: ref.watch(uiStateModeProvider),
        emptyTitle: '연결된 기기가 없습니다',
        emptySubtitle: 'PC 허브의 QR 코드를 스캔해 기기를 페어링하세요.',
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            TdaySpace.s16,
            TdaySpace.s16,
            TdaySpace.s16,
            TdaySpace.listBottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.hasNetworkWarning) ...[
                _DiagnosticsBanner(onOpenGuide: _showDiagnosticsDialog),
                const SizedBox(height: TdaySpace.s16),
              ],
              if (isWide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _DesktopHubCard(
                        mdnsIp: widget.mdnsIp,
                        port: widget.dedicatedPort,
                        devices: devices,
                        onDisconnect: (id) {
                          _store.removePairedDevice(id);
                        },
                      ),
                    ),
                    const SizedBox(width: TdaySpace.s16),
                    Expanded(
                      child: _MobileSyncCard(
                        queueCount: _queueCount,
                        lastSyncedLabel: _lastSyncedLabel,
                        isSyncing: _isSyncing,
                        hasDevices: devices.isNotEmpty,
                        onSyncNow: _syncNow,
                        onManualIp: _showManualIpDialog,
                      ),
                    ),
                  ],
                )
              else ...[
                _MobileSyncCard(
                  queueCount: _queueCount,
                  lastSyncedLabel: _lastSyncedLabel,
                  isSyncing: _isSyncing,
                  hasDevices: devices.isNotEmpty,
                  onSyncNow: _syncNow,
                  onManualIp: _showManualIpDialog,
                ),
                const SizedBox(height: TdaySpace.s16),
                _DesktopHubCard(
                  mdnsIp: widget.mdnsIp,
                  port: widget.dedicatedPort,
                  devices: devices,
                  onDisconnect: (id) {
                    _store.removePairedDevice(id);
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DiagnosticsBanner extends StatelessWidget {
  const _DiagnosticsBanner({required this.onOpenGuide});

  final VoidCallback onOpenGuide;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.errorContainer,
      child: ListTile(
        leading: Icon(
          Icons.warning_amber_rounded,
          color: scheme.onErrorContainer,
        ),
        title: Text(
          '공용 Wi-Fi / VPN / 방화벽 감지됨',
          style: TextStyle(color: scheme.onErrorContainer),
        ),
        subtitle: Text(
          'AP Isolation 또는 방화벽이 포트 42817을 차단할 수 있습니다.',
          style: TextStyle(color: scheme.onErrorContainer),
        ),
        trailing: TextButton(
          onPressed: onOpenGuide,
          child: const Text('해결 가이드'),
        ),
      ),
    );
  }
}

class _DesktopHubCard extends StatelessWidget {
  const _DesktopHubCard({
    required this.mdnsIp,
    required this.port,
    required this.devices,
    required this.onDisconnect,
  });

  final String mdnsIp;
  final int port;
  final List<PairedDevice> devices;
  final ValueChanged<String> onDisconnect;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tday PC Hub - 기기 연결', style: text.titleMedium),
            const SizedBox(height: TdaySpace.s12),
            Center(
              child: Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(TdayRadius.md),
                ),
                alignment: Alignment.center,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.qr_code_2, size: 72, color: scheme.primary),
                    Text('인증서 피닝 QR', style: text.labelSmall),
                  ],
                ),
              ),
            ),
            const SizedBox(height: TdaySpace.s12),
            Text('mDNS IP: $mdnsIp', style: text.bodyMedium?.tabular),
            Text('Tday 전용 포트: $port (허용됨)', style: text.bodyMedium?.tabular),
            const Divider(height: TdaySpace.s24),
            Text('연결된 기기 (${devices.length})', style: text.titleSmall?.tabular),
            if (devices.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: TdaySpace.s8),
                child: Text(
                  '연결된 기기 없음',
                  style: text.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ...devices.map(
              (d) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.smartphone),
                title: Text(d.name),
                subtitle: Text(
                  '${d.host}:${d.port}',
                  style: text.bodySmall?.tabular,
                ),
                trailing: TextButton(
                  onPressed: () => onDisconnect(d.id),
                  child: const Text('해제'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MobileSyncCard extends StatelessWidget {
  const _MobileSyncCard({
    required this.queueCount,
    required this.lastSyncedLabel,
    required this.isSyncing,
    required this.hasDevices,
    required this.onSyncNow,
    required this.onManualIp,
  });

  final int queueCount;
  final String lastSyncedLabel;
  final bool isSyncing;
  final bool hasDevices;
  final VoidCallback onSyncNow;
  final VoidCallback onManualIp;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('동기화 상태', style: text.titleMedium),
            if (!hasDevices) ...[
              const SizedBox(height: TdaySpace.s4),
              Text(
                '로컬 전용 모드 (연결된 PC 없음)',
                style: text.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: TdaySpace.s12),
            Text('대기 큐: $queueCount건', style: text.titleLarge?.tabular),
            const SizedBox(height: TdaySpace.s4),
            Text('마지막 동기화: $lastSyncedLabel', style: text.bodyMedium?.tabular),
            const SizedBox(height: TdaySpace.s16),
            FilledButton.icon(
              onPressed: isSyncing ? null : onSyncNow,
              icon: const Icon(Icons.sync),
              label: Text(isSyncing ? '동기화 중...' : '지금 LAN 동기화'),
            ),
            const SizedBox(height: TdaySpace.s8),
            OutlinedButton(
              onPressed: onManualIp,
              child: const Text('mDNS 실패 시 IP 직접 입력'),
            ),
          ],
        ),
      ),
    );
  }
}
