import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/platform/platform.dart';
import '../../../core/widgets/tday_snackbar.dart';
import '../../../theme/tday_theme.dart';
import '../data/collected_data_ingest.dart';
import '../data/lan_client_controller.dart';
import '../data/lan_providers.dart';
import 'manual_pairing_dialog.dart';
import 'pairing_strings.dart';

/// SCR-002 phone side: scan the PC QR, then sync with the paired PC.
class ClientPairingView extends ConsumerWidget {
  const ClientPairingView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(tdayStoreProvider);
    final isBusy = ref.watch(lanClientProvider);
    final hub = ref.read(lanClientProvider.notifier).pairedHub;
    final actions = _ClientActions(ref: ref, context: context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: hub == null
            ? _UnpairedBody(
                isBusy: isBusy,
                voiceChunkCount: store.voiceChunks.length,
                actions: actions,
              )
            : _PairedBody(
                hub: hub,
                queueCount: store.pendingQueueCount,
                voiceChunkCount: store.voiceChunks.length,
                nowUtc: ref.read(lanClockProvider)(),
                isBusy: isBusy,
                actions: actions,
              ),
      ),
    );
  }
}

/// Button handlers of the phone view; each shows its outcome as a snackbar.
class _ClientActions {
  const _ClientActions({required this.ref, required this.context});

  final WidgetRef ref;
  final BuildContext context;

  LanClientController get _client => ref.read(lanClientProvider.notifier);

  Future<Map<String, Object?>> togglePhoneVad() async {
    final bridge = ref.read(collectorBridgeProvider);
    final res = await bridge.togglePhoneVoiceCapture();
    await ingestCollectedData(ref.read(tdayStoreProvider), bridge);
    final vadState =
        res['vadState'] as String? ??
        (res['isRecording'] == true ? 'recording' : 'off');
    if (context.mounted) {
      final msg = switch (vadState) {
        'armed_standby' => '대기 중 · 워치 VAD 중단 시 자동 인계됩니다.',
        'recording' => '백업 녹음 중 · 폰 마이크로 저전력 VAD 수집을 시작했습니다.',
        _ => '폰 저전력 VAD 백업을 껐습니다.',
      };
      _show(msg);
    }
    return res;
  }

  Future<void> scan() async {
    final raw = await context.push<String>(TdayRoute.pairingScan);
    if (raw == null || !context.mounted) return;
    final LanPairingPayload payload;
    try {
      payload = LanPairingPayload.decodeQr(raw);
    } on FormatException {
      _show(PairingStrings.errorBadQr);
      return;
    } on LanSyncException {
      _show(PairingStrings.errorNotLan);
      return;
    }
    await _pair(payload);
  }

  Future<void> manual() async {
    final payload = await showManualPairingDialog(context);
    if (payload == null || !context.mounted) return;
    await _pair(payload);
  }

  Future<void> _pair(LanPairingPayload payload) async {
    final outcome = await _client.pair(payload);
    if (!context.mounted) return;
    if (outcome is LanPaired) {
      final syncOutcome = await _client.syncNow();
      if (!context.mounted) return;
      _show(
        syncOutcome is LanSynced && syncOutcome.received > 0
            ? '${PairingStrings.outcome(outcome)} (${syncOutcome.received}건 동기화됨)'
            : PairingStrings.outcome(outcome),
      );
      return;
    }
    _show(PairingStrings.outcome(outcome));
  }

  Future<void> sync() async {
    final outcome = await _client.syncNow();
    if (!context.mounted) return;
    _show(PairingStrings.outcome(outcome));
  }

  void unpair(String hubId) => _client.unpair(hubId);

  void _show(String message) {
    showTdaySnackBar(context, message: message);
  }
}

class _UnpairedBody extends StatelessWidget {
  const _UnpairedBody({
    required this.isBusy,
    required this.voiceChunkCount,
    required this.actions,
  });

  final bool isBusy;
  final int voiceChunkCount;
  final _ClientActions actions;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (voiceChunkCount > 0) ...[
          _WatchInboxBanner(voiceChunkCount: voiceChunkCount),
          const SizedBox(height: TdaySpace.s12),
        ],
        _PhoneVadOffloadCard(actions: actions),
        const SizedBox(height: TdaySpace.s12),
        Icon(Icons.qr_code_scanner, size: _heroIcon, color: scheme.primary),
        const SizedBox(height: TdaySpace.s12),
        Text(
          PairingStrings.notPaired,
          style: text.titleMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: TdaySpace.s8),
        Text(
          PairingStrings.notPairedGuide,
          style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: TdaySpace.s24),
        FilledButton.icon(
          onPressed: isBusy ? null : actions.scan,
          icon: const Icon(Icons.qr_code_scanner),
          label: Text(isBusy ? PairingStrings.pairing : PairingStrings.scanQr),
        ),
        const SizedBox(height: TdaySpace.s8),
        OutlinedButton(
          onPressed: isBusy ? null : actions.manual,
          child: const Text(PairingStrings.manualEntry),
        ),
      ],
    );
  }

  static const double _heroIcon = 56;
}

class _PairedBody extends StatelessWidget {
  const _PairedBody({
    required this.hub,
    required this.queueCount,
    required this.voiceChunkCount,
    required this.nowUtc,
    required this.isBusy,
    required this.actions,
  });

  final PairedDevice hub;
  final int queueCount;
  final int voiceChunkCount;
  final DateTime nowUtc;
  final bool isBusy;
  final _ClientActions actions;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final ago = PairingStrings.syncedAgo(hub.lastSyncedAtUtc, nowUtc);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (voiceChunkCount > 0) ...[
          _WatchInboxBanner(voiceChunkCount: voiceChunkCount),
          const SizedBox(height: TdaySpace.s12),
        ],
        _PhoneVadOffloadCard(actions: actions),
        const SizedBox(height: TdaySpace.s12),
        Text(PairingStrings.syncTitle, style: text.titleMedium),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            hub.isConnected ? Icons.computer : Icons.desktop_access_disabled,
            color: hub.isConnected ? scheme.primary : scheme.error,
          ),
          title: Text(hub.name),
          subtitle: Text(
            '${hub.host}:${hub.port} · ${hub.isConnected ? PairingStrings.connected : PairingStrings.offline}',
            style: text.bodySmall?.tabular,
          ),
          trailing: TextButton(
            onPressed: isBusy ? null : () => actions.unpair(hub.id),
            child: const Text(PairingStrings.disconnect),
          ),
        ),
        Text(PairingStrings.queue(queueCount), style: text.titleLarge?.tabular),
        const SizedBox(height: TdaySpace.s4),
        Text(PairingStrings.lastSynced(ago), style: text.bodyMedium?.tabular),
        const SizedBox(height: TdaySpace.s16),
        FilledButton.icon(
          onPressed: isBusy ? null : actions.sync,
          icon: const Icon(Icons.sync),
          label: Text(isBusy ? PairingStrings.syncing : PairingStrings.syncNow),
        ),
        const SizedBox(height: TdaySpace.s8),
        OutlinedButton.icon(
          onPressed: isBusy ? null : actions.scan,
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text(PairingStrings.rescanQr),
        ),
      ],
    );
  }
}

class _WatchInboxBanner extends StatelessWidget {
  const _WatchInboxBanner({required this.voiceChunkCount});

  final int voiceChunkCount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(TdaySpace.s12),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(TdaySpace.s12),
      ),
      child: Row(
        children: [
          Icon(Icons.watch, color: scheme.primary),
          const SizedBox(width: TdaySpace.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '워치 수신 음성 $voiceChunkCount건 보관 중',
                  style: text.titleSmall?.tabular,
                ),
                const SizedBox(height: TdaySpace.s4),
                Text(
                  'PC와 동기화하면 자동 전사 후 일기가 생성됩니다.',
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PhoneVadOffloadCard extends ConsumerStatefulWidget {
  const _PhoneVadOffloadCard({required this.actions});

  final _ClientActions actions;

  @override
  ConsumerState<_PhoneVadOffloadCard> createState() =>
      _PhoneVadOffloadCardState();
}

class _PhoneVadOffloadCardState extends ConsumerState<_PhoneVadOffloadCard> {
  String _vadState = 'off';
  int? _watchBatteryPct;
  bool _loading = false;

  void _applyStatus(Map<String, Object?> status) {
    final rawVad = status['vadState'];
    if (rawVad is String && rawVad.isNotEmpty) {
      _vadState = rawVad;
    } else {
      _vadState = status['isRecording'] == true ? 'recording' : 'off';
    }
    final battery = status['watchBatteryPct'];
    _watchBatteryPct = battery is num ? battery.toInt() : null;
  }

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      final status = await ref
          .read(collectorBridgeProvider)
          .getPhoneVoiceCaptureStatus();
      if (mounted) {
        setState(() => _applyStatus(status));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final isArmed = _vadState == 'armed_standby';
    final isRecording = _vadState == 'recording';
    final isEnabled = isArmed || isRecording;

    final IconData iconData;
    final Color iconColor;
    final String statusLabel;
    final String buttonLabel;

    if (isRecording) {
      iconData = Icons.mic;
      iconColor = scheme.error;
      statusLabel = '백업 녹음 중';
      buttonLabel = '중지';
    } else if (isArmed) {
      iconData = Icons.hearing;
      iconColor = scheme.primary;
      statusLabel = _watchBatteryPct != null
          ? '대기 중 · 워치 VAD 중단 시 자동 인계 (워치 $_watchBatteryPct%)'
          : '대기 중 · 워치 VAD 중단 시 자동 인계';
      buttonLabel = '끄기';
    } else {
      iconData = Icons.mic_none;
      iconColor = scheme.onSurfaceVariant;
      statusLabel = '꺼짐';
      buttonLabel = '켜기';
    }

    return Container(
      padding: const EdgeInsets.all(TdaySpace.s12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(TdaySpace.s12),
      ),
      child: Row(
        children: [
          Icon(iconData, color: iconColor),
          const SizedBox(width: TdaySpace.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '폰 저전력 VAD 백업',
                  style: text.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: TdaySpace.s4),
                Text(
                  statusLabel,
                  style: text.bodySmall?.copyWith(
                    color: isEnabled
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: TdaySpace.s8),
          FilledButton.tonal(
            onPressed: _loading
                ? null
                : () async {
                    setState(() => _loading = true);
                    final status = await widget.actions.togglePhoneVad();
                    if (mounted) {
                      setState(() {
                        _applyStatus(status);
                        _loading = false;
                      });
                    }
                  },
            child: Text(buttonLabel),
          ),
        ],
      ),
    );
  }
}
