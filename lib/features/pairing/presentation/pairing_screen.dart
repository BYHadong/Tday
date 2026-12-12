import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/platform.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';

/// SCR-002: PC-mobile QR pairing, LAN sync status, and network diagnostics.
class PairingScreen extends StatefulWidget {
  const PairingScreen({
    super.key,
    this.store,
    this.collectorBridge,
    this.mode = UiStateMode.content,
    this.queueCount = 14,
    this.mdnsIp = '192.168.0.12',
    this.dedicatedPort = 42817,
    this.hasNetworkWarning = true,
  });

  final TdayStore? store;
  final CollectorPlatformBridge? collectorBridge;
  final UiStateMode mode;
  final int queueCount;
  final String mdnsIp;
  final int dedicatedPort;
  final bool hasNetworkWarning;

  @override
  State<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends State<PairingScreen> {
  late int _queueCount = widget.queueCount;
  String _lastSyncedLabel = '10분 전';
  bool _isSyncing = false;
  final List<PairedDevice> _devices = [
    const PairedDevice(
      id: 'dev_1',
      name: 'Galaxy S25',
      platform: 'Android',
      host: '192.168.0.24',
      port: 42817,
      isConnected: true,
    ),
  ];

  late final CollectorPlatformBridge _bridge =
      widget.collectorBridge ?? SimulatedCollectorBridge();

  Future<void> _syncNow() async {
    setState(() => _isSyncing = true);
    await _bridge.drainQueuedNotifications();
    await _bridge.clearQueuedNotifications();
    final s = widget.store;
    if (s != null) {
      s.updateAppSettings(s.appSettings.copyWith(isLanConnected: true));
    }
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

  void _showManualIpDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('IP 직접 입력'),
        content: const TextField(
          decoration: InputDecoration(
            labelText: 'PC IP 주소 (예: 192.168.0.12:42817)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('연결'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 1024;

    return Scaffold(
      appBar: AppBar(title: const Text('PC 연결 및 동기화')),
      body: TdayStateView(
        mode: widget.mode,
        emptyTitle: '연결된 기기가 없습니다',
        emptySubtitle: 'PC 허브의 QR 코드를 스캔해 기기를 페어링하세요.',
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            TdaySpace.s16,
            TdaySpace.s16,
            TdaySpace.s16,
            96,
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
                        devices: _devices,
                        onDisconnect: (id) => setState(
                          () => _devices.removeWhere((d) => d.id == id),
                        ),
                      ),
                    ),
                    const SizedBox(width: TdaySpace.s16),
                    Expanded(
                      child: _MobileSyncCard(
                        queueCount: _queueCount,
                        lastSyncedLabel: _lastSyncedLabel,
                        isSyncing: _isSyncing,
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
                  onSyncNow: _syncNow,
                  onManualIp: _showManualIpDialog,
                ),
                const SizedBox(height: TdaySpace.s16),
                _DesktopHubCard(
                  mdnsIp: widget.mdnsIp,
                  port: widget.dedicatedPort,
                  devices: _devices,
                  onDisconnect: (id) => setState(
                    () => _devices.removeWhere((d) => d.id == id),
                  ),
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
        leading: Icon(Icons.warning_amber_rounded, color: scheme.onErrorContainer),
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
            ...devices.map(
              (d) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.smartphone),
                title: Text(d.name),
                subtitle: Text('${d.host}:${d.port}', style: text.bodySmall?.tabular),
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
    required this.onSyncNow,
    required this.onManualIp,
  });

  final int queueCount;
  final String lastSyncedLabel;
  final bool isSyncing;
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
