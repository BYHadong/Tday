import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../theme/tday_theme.dart';
import '../data/lan_hub_controller.dart';
import '../data/lan_providers.dart';
import 'hub_qr_card.dart';
import 'pairing_strings.dart';
import 'watch_voice_pipeline_card.dart';

/// SCR-002 PC side: pairing QR (shown immediately) and the paired phones.
class HubPairingView extends ConsumerStatefulWidget {
  const HubPairingView({super.key, required this.isWide});

  final bool isWide;

  @override
  ConsumerState<HubPairingView> createState() => _HubPairingViewState();
}

class _HubPairingViewState extends ConsumerState<HubPairingView> {
  @override
  void initState() {
    super.initState();
    // Starting is idempotent; the app also starts the hub at launch on PCs.
    Future.microtask(() => ref.read(lanHubProvider.notifier).start());
  }

  @override
  Widget build(BuildContext context) {
    final hub = ref.watch(lanHubProvider);
    final store = ref.watch(tdayStoreProvider);
    final phones = store.pairedDevices
        .where((d) => d.authToken.isNotEmpty)
        .toList(growable: false);
    final now = ref.read(lanClockProvider)();
    final qr = HubQrCard(state: hub);
    final devices = _PairedPhonesCard(
      phones: phones,
      nowUtc: now,
      onDisconnect: (id) => ref.read(tdayStoreProvider).removePairedDevice(id),
    );
    const watchPipeline = WatchVoicePipelineCard();
    if (!widget.isWide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          qr,
          const SizedBox(height: TdaySpace.s16),
          devices,
          const SizedBox(height: TdaySpace.s16),
          watchPipeline,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: qr),
            const SizedBox(width: TdaySpace.s16),
            Expanded(child: devices),
          ],
        ),
        const SizedBox(height: TdaySpace.s16),
        watchPipeline,
      ],
    );
  }
}

class _PairedPhonesCard extends StatelessWidget {
  const _PairedPhonesCard({
    required this.phones,
    required this.nowUtc,
    required this.onDisconnect,
  });

  final List<PairedDevice> phones;
  final DateTime nowUtc;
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
            Text(
              '${PairingStrings.connectedDevices} (${phones.length})',
              style: text.titleMedium?.tabular,
            ),
            const SizedBox(height: TdaySpace.s8),
            if (phones.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: TdaySpace.s8),
                child: Text(
                  PairingStrings.noDevices,
                  style: text.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            for (final phone in phones)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.smartphone),
                title: Text(phone.name),
                subtitle: Text(
                  '${phone.host} · '
                  '${PairingStrings.syncedAgo(phone.lastSyncedAtUtc, nowUtc)}',
                  style: text.bodySmall?.tabular,
                ),
                trailing: TextButton(
                  onPressed: () => onDisconnect(phone.id),
                  child: const Text(PairingStrings.disconnect),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
