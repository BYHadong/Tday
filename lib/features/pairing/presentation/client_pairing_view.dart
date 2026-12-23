import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/platform/platform.dart';
import '../../../theme/tday_theme.dart';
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
            ? _UnpairedBody(isBusy: isBusy, actions: actions)
            : _PairedBody(
                hub: hub,
                queueCount: store.pendingQueueCount,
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
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _UnpairedBody extends StatelessWidget {
  const _UnpairedBody({required this.isBusy, required this.actions});

  final bool isBusy;
  final _ClientActions actions;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
    required this.nowUtc,
    required this.isBusy,
    required this.actions,
  });

  final PairedDevice hub;
  final int queueCount;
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
