import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/platform/platform.dart';
import '../../../theme/tday_theme.dart';
import '../data/lan_hub_controller.dart';
import 'pairing_strings.dart';

/// The PC hub's pairing QR with its address, one-time code and actions.
class HubQrCard extends ConsumerWidget {
  const HubQrCard({super.key, required this.state});

  final LanHubState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final hub = ref.read(lanHubProvider.notifier);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(PairingStrings.hubTitle, style: text.titleMedium),
            const SizedBox(height: TdaySpace.s16),
            switch (state.status) {
              LanHubStatus.stopped ||
              LanHubStatus.starting => const _HubMessage(
                icon: Icons.hourglass_top,
                message: PairingStrings.hubStarting,
                showProgress: true,
              ),
              LanHubStatus.failed => _HubMessage(
                icon: Icons.error_outline,
                message: state.failure == LanFailureKind.unsupported || kIsWeb
                    ? PairingStrings.hubWebPreview
                    : PairingStrings.hubFailed,
                actionLabel: PairingStrings.retry,
                onAction: hub.start,
              ),
              LanHubStatus.running => _RunningHub(state: state),
            },
          ],
        ),
      ),
    );
  }
}

class _RunningHub extends ConsumerWidget {
  const _RunningHub({required this.state});

  final LanHubState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final payload = state.pairingPayload;
    final hub = ref.read(lanHubProvider.notifier);
    if (payload == null) {
      return _HubMessage(
        icon: Icons.wifi_off,
        message: PairingStrings.hubNoAddress,
        actionLabel: PairingStrings.refreshAddresses,
        onAction: hub.refreshAddresses,
      );
    }
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(PairingStrings.hubGuide, style: text.bodyMedium),
        const SizedBox(height: TdaySpace.s16),
        Center(child: _PairingQr(data: payload.encodeQr())),
        const SizedBox(height: TdaySpace.s16),
        Center(
          child: Text(
            '${PairingStrings.pairingCode}  ${_spaced(payload.pairingCode)}',
            style: text.headlineSmall?.tabular,
          ),
        ),
        const SizedBox(height: TdaySpace.s12),
        if (state.addresses.length > 1)
          Wrap(
            spacing: TdaySpace.s8,
            runSpacing: TdaySpace.s8,
            children: [
              for (final address in state.addresses)
                ChoiceChip(
                  label: Text(address, style: text.labelLarge?.tabular),
                  selected: address == state.selectedHost,
                  onSelected: (_) => hub.selectHost(address),
                ),
            ],
          ),
        const SizedBox(height: TdaySpace.s8),
        Text(
          '${PairingStrings.address}: ${payload.host}:${payload.port}',
          style: text.bodyMedium?.tabular,
        ),
        const SizedBox(height: TdaySpace.s4),
        Text(
          PairingStrings.firewallHint,
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: TdaySpace.s12),
        Wrap(
          spacing: TdaySpace.s8,
          runSpacing: TdaySpace.s8,
          children: [
            OutlinedButton.icon(
              onPressed: hub.regenerateCode,
              icon: const Icon(Icons.refresh),
              label: const Text(PairingStrings.newCode),
            ),
            TextButton.icon(
              onPressed: hub.refreshAddresses,
              icon: const Icon(Icons.wifi_find),
              label: const Text(PairingStrings.refreshAddresses),
            ),
          ],
        ),
      ],
    );
  }

  static String _spaced(String code) {
    final half = code.length ~/ 2;
    return '${code.substring(0, half)} ${code.substring(half)}';
  }
}

/// QR drawn dark-on-light in both themes: camera scanners read inverted
/// (light-on-dark) codes unreliably, so this keeps the light scheme colors.
class _PairingQr extends StatelessWidget {
  const _PairingQr({required this.data});

  final String data;

  static const double _size = 232;

  @override
  Widget build(BuildContext context) {
    const light = TdayColorSchemes.light;
    return Semantics(
      label: PairingStrings.qrSemantics,
      image: true,
      child: Container(
        padding: const EdgeInsets.all(TdaySpace.s12),
        decoration: BoxDecoration(
          color: light.surface,
          borderRadius: BorderRadius.circular(TdayRadius.md),
        ),
        child: QrImageView(
          data: data,
          size: _size,
          backgroundColor: light.surface,
          eyeStyle: QrEyeStyle(
            eyeShape: QrEyeShape.square,
            color: light.onSurface,
          ),
          dataModuleStyle: QrDataModuleStyle(
            dataModuleShape: QrDataModuleShape.square,
            color: light.onSurface,
          ),
        ),
      ),
    );
  }
}

class _HubMessage extends StatelessWidget {
  const _HubMessage({
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.showProgress = false,
  });

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool showProgress;

  static const double _iconSize = 48;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = actionLabel;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: TdaySpace.s24),
      child: Column(
        children: [
          if (showProgress)
            const CircularProgressIndicator()
          else
            Icon(icon, size: _iconSize, color: scheme.onSurfaceVariant),
          const SizedBox(height: TdaySpace.s12),
          Text(message, textAlign: TextAlign.center),
          if (label != null) ...[
            const SizedBox(height: TdaySpace.s12),
            OutlinedButton(onPressed: onAction, child: Text(label)),
          ],
        ],
      ),
    );
  }
}
