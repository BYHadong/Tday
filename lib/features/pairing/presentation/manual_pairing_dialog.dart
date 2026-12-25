import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/platform/platform.dart';
import '../../../theme/tday_theme.dart';
import 'pairing_strings.dart';

/// Asks for the PC address and pairing code (or a pasted `tday://pair`
/// link) when the camera cannot be used. Returns `null` when cancelled.
Future<LanPairingPayload?> showManualPairingDialog(BuildContext context) {
  return showDialog<LanPairingPayload>(
    context: context,
    builder: (_) => const _ManualPairingDialog(),
  );
}

/// Parses the dialog input into a payload, or returns an error message.
///
/// Public for unit tests.
({LanPairingPayload? payload, String? error}) parseManualPairingInput(
  String addressInput,
  String codeInput,
) {
  final address = addressInput.trim();
  if (address.isEmpty) {
    return (payload: null, error: PairingStrings.errorEmptyAddress);
  }
  if (LanPairingPayload.looksLikePairingUri(address)) {
    try {
      return (payload: LanPairingPayload.decodeQr(address), error: null);
    } on FormatException {
      return (payload: null, error: PairingStrings.errorBadQr);
    } on LanSyncException {
      return (payload: null, error: PairingStrings.errorNotLan);
    }
  }
  final parts = address.split(':');
  if (parts.length > 2) return (payload: null, error: PairingStrings.errorPort);
  final host = parts.first.trim();
  var port = kTdayDefaultLanPort;
  if (parts.length == 2) {
    final parsed = int.tryParse(parts[1].trim());
    if (parsed == null || parsed <= 0 || parsed > 65535) {
      return (payload: null, error: PairingStrings.errorPort);
    }
    port = parsed;
  }
  if (!LanHostGuard.isAllowedLanHost(host)) {
    return (payload: null, error: PairingStrings.errorNotLan);
  }
  final code = codeInput.replaceAll(' ', '');
  if (code.length != LanProtocol.pairingCodeLength ||
      int.tryParse(code) == null) {
    return (payload: null, error: PairingStrings.errorCode);
  }
  return (
    payload: LanPairingPayload(
      host: host,
      port: port,
      pairingCode: code,
      hubId: '',
      hubName: host,
    ),
    error: null,
  );
}

class _ManualPairingDialog extends StatefulWidget {
  const _ManualPairingDialog();

  @override
  State<_ManualPairingDialog> createState() => _ManualPairingDialogState();
}

class _ManualPairingDialogState extends State<_ManualPairingDialog> {
  final _address = TextEditingController();
  final _code = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    _code.dispose();
    super.dispose();
  }

  void _submit() {
    final result = parseManualPairingInput(_address.text, _code.text);
    final payload = result.payload;
    if (payload == null) {
      setState(() => _error = result.error);
      return;
    }
    Navigator.of(context).pop(payload);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(PairingStrings.manualTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(PairingStrings.manualGuide),
            const SizedBox(height: TdaySpace.s12),
            TextField(
              controller: _address,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: PairingStrings.manualAddressLabel,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: TdaySpace.s12),
            TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: PairingStrings.manualCodeLabel,
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(PairingStrings.cancel),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text(PairingStrings.connect),
        ),
      ],
    );
  }
}
