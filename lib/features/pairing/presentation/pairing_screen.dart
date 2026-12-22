import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/navigation/navigation.dart';
import '../../../core/platform/platform.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import '../data/lan_providers.dart';
import 'client_pairing_view.dart';
import 'hub_pairing_view.dart';
import 'pairing_strings.dart';

/// SCR-002: PC-mobile QR pairing, LAN sync status, and network diagnostics.
///
/// A PC shows its pairing QR right away; a phone shows "PC QR 스캔하기" and,
/// once paired, the sync status.
class PairingScreen extends ConsumerWidget {
  const PairingScreen({super.key, this.hasNetworkWarning = false});

  /// Shows the AP-isolation/VPN/firewall banner (diagnostics result).
  final bool hasNetworkWarning;

  static const double _wideBreakpoint = 1024;
  static const double _maxContentWidth = 1080;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isWide = MediaQuery.sizeOf(context).width >= _wideBreakpoint;
    final hideAppBar = TdayDesktopShellScope.isActive(context) && isWide;
    final role =
        ref.watch(lanRoleProvider) ?? (isWide ? LanRole.hub : LanRole.client);
    return Scaffold(
      appBar: hideAppBar
          ? null
          : AppBar(title: const Text(PairingStrings.title)),
      body: TdayStateView(
        mode: ref.watch(uiStateModeProvider),
        emptyTitle: PairingStrings.notPaired,
        emptySubtitle: PairingStrings.notPairedGuide,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            TdaySpace.s16,
            TdaySpace.s16,
            TdaySpace.s16,
            TdaySpace.listBottom,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxContentWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (hasNetworkWarning) ...[
                    const _DiagnosticsBanner(),
                    const SizedBox(height: TdaySpace.s16),
                  ],
                  switch (role) {
                    LanRole.hub => HubPairingView(isWide: isWide),
                    LanRole.client => const ClientPairingView(),
                  },
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DiagnosticsBanner extends StatelessWidget {
  const _DiagnosticsBanner();

  void _openGuide(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(PairingStrings.diagnosticsTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(PairingStrings.diagnosticsAp),
            const SizedBox(height: TdaySpace.s8),
            const Text(PairingStrings.diagnosticsVpn),
            const SizedBox(height: TdaySpace.s8),
            Text(PairingStrings.diagnosticsFirewall(kTdayDefaultLanPort)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(PairingStrings.ok),
          ),
        ],
      ),
    );
  }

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
          PairingStrings.diagnosticsBannerTitle,
          style: TextStyle(color: scheme.onErrorContainer),
        ),
        subtitle: Text(
          PairingStrings.diagnosticsBannerBody(kTdayDefaultLanPort),
          style: TextStyle(color: scheme.onErrorContainer),
        ),
        trailing: TextButton(
          onPressed: () => _openGuide(context),
          child: const Text(PairingStrings.openGuide),
        ),
      ),
    );
  }
}
