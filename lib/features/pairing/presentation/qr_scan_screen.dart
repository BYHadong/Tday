import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/platform/platform.dart';
import '../../../theme/tday_theme.dart';
import 'pairing_strings.dart';

/// Full-screen camera that scans the PC's pairing QR and pops with the raw
/// `tday://pair` text. Other QR codes are ignored so a stray code nearby does
/// not end the scan.
class QrScanScreen extends StatefulWidget {
  const QrScanScreen({super.key});

  @override
  State<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<QrScanScreen> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _done = false;

  static const double _windowFraction = 0.7;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw != null && LanPairingPayload.looksLikePairingUri(raw)) {
        _done = true;
        context.pop(raw);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text(PairingStrings.scanTitle)),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final side = constraints.biggest.shortestSide * _windowFraction;
          final window = Rect.fromCenter(
            center: constraints.biggest.center(Offset.zero),
            width: side,
            height: side,
          );
          return Stack(
            fit: StackFit.expand,
            children: [
              MobileScanner(
                controller: _controller,
                onDetect: _onDetect,
                scanWindow: window,
                errorBuilder: (context, error) => const _CameraError(),
              ),
              IgnorePointer(
                child: CustomPaint(
                  painter: _WindowFramePainter(
                    window: window,
                    color: scheme.primary,
                  ),
                ),
              ),
              Positioned(
                left: TdaySpace.s24,
                right: TdaySpace.s24,
                bottom: TdaySpace.s32,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(TdaySpace.s12),
                    child: Text(
                      PairingStrings.scanGuide,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CameraError extends StatelessWidget {
  const _CameraError();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: const Center(
        child: Padding(
          padding: EdgeInsets.all(TdaySpace.s24),
          child: Text(PairingStrings.cameraError, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}

/// Outlines the scan window so the user knows where to aim.
class _WindowFramePainter extends CustomPainter {
  const _WindowFramePainter({required this.window, required this.color});

  final Rect window;
  final Color color;

  static const double _stroke = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke;
    canvas.drawRRect(
      RRect.fromRectAndRadius(window, const Radius.circular(TdayRadius.lg)),
      paint,
    );
  }

  @override
  bool shouldRepaint(_WindowFramePainter old) =>
      old.window != window || old.color != color;
}
