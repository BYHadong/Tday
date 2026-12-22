import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../theme/tday_theme.dart';

/// Official brand service marks rendered as crisp vector badges.
enum BrandServiceKind {
  google,
  microsoft,
  googleCalendar,
  googleTasks,
  googleDrive,
  gmail,
  oneDrive,
  microsoftTodo,
  gemini,
  localAi,
}

/// Rounded vector brand badge for account & service integration rows.
class TdayBrandServiceBadge extends StatelessWidget {
  const TdayBrandServiceBadge({super.key, required this.kind, this.size = 32});

  final BrandServiceKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(TdayRadius.md),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: CustomPaint(
        size: Size.square(size * 0.62),
        painter: _BrandPainter(kind: kind),
      ),
    );
  }
}

class _BrandPainter extends CustomPainter {
  const _BrandPainter({required this.kind});

  final BrandServiceKind kind;

  @override
  void paint(Canvas canvas, Size size) {
    switch (kind) {
      case BrandServiceKind.google:
        _paintGoogleG(canvas, size);
      case BrandServiceKind.microsoft:
        _paintMicrosoft(canvas, size);
      case BrandServiceKind.googleCalendar:
        _paintCalendar(canvas, size);
      case BrandServiceKind.googleTasks:
        _paintTasks(canvas, size);
      case BrandServiceKind.googleDrive:
        _paintDrive(canvas, size);
      case BrandServiceKind.gmail:
        _paintGmail(canvas, size);
      case BrandServiceKind.oneDrive:
        _paintOneDrive(canvas, size);
      case BrandServiceKind.microsoftTodo:
        _paintMicrosoftTodo(canvas, size);
      case BrandServiceKind.gemini:
        _paintGemini(canvas, size);
      case BrandServiceKind.localAi:
        _paintLocalAi(canvas, size);
    }
  }

  void _paintGoogleG(Canvas canvas, Size size) {
    final r = size.width * 0.42;
    final c = Offset(size.width / 2, size.height / 2);
    final rect = Rect.fromCircle(center: c, radius: r);
    final stroke = size.width * 0.18;
    void arc(Color color, double start, double sweep) {
      canvas.drawArc(
        rect,
        start,
        sweep,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.butt,
      );
    }

    arc(const Color(0xFFEA4335), -math.pi * 0.85, math.pi * 0.65);
    arc(const Color(0xFFFBBC05), math.pi * 0.75, math.pi * 0.42);
    arc(const Color(0xFF34A853), math.pi * 0.15, math.pi * 0.62);
    arc(const Color(0xFF4285F4), -math.pi * 0.18, math.pi * 0.36);
    canvas.drawLine(
      c,
      Offset(c.dx + r + stroke * 0.35, c.dy),
      Paint()
        ..color = const Color(0xFF4285F4)
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt,
    );
  }

  void _paintMicrosoft(Canvas canvas, Size size) {
    final gap = size.width * 0.08;
    final cell = (size.width - gap) / 2;
    final colors = [
      const Color(0xFFF25022),
      const Color(0xFF7FBA00),
      const Color(0xFF00A4EF),
      const Color(0xFFFFB900),
    ];
    for (var i = 0; i < 4; i++) {
      final col = i % 2;
      final row = i ~/ 2;
      canvas.drawRect(
        Rect.fromLTWH(col * (cell + gap), row * (cell + gap), cell, cell),
        Paint()..color = colors[i],
      );
    }
  }

  void _paintCalendar(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(size.width * 0.18)),
      Paint()..color = const Color(0xFF4285F4),
    );
    final inner = Rect.fromLTWH(
      size.width * 0.18,
      size.height * 0.24,
      size.width * 0.64,
      size.height * 0.58,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(inner, Radius.circular(size.width * 0.08)),
      Paint()..color = const Color(0xFFFFFFFF),
    );
    final tp = TextPainter(
      text: TextSpan(
        text: '31',
        style: TextStyle(
          color: const Color(0xFF1A73E8),
          fontSize: size.width * 0.36,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset((size.width - tp.width) / 2, size.height * 0.53 - tp.height / 2),
    );
  }

  void _paintTasks(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    canvas.drawCircle(
      c,
      size.width * 0.45,
      Paint()..color = const Color(0xFF4285F4),
    );
    final path = Path()
      ..moveTo(size.width * 0.28, size.height * 0.52)
      ..lineTo(size.width * 0.44, size.height * 0.68)
      ..lineTo(size.width * 0.74, size.height * 0.34);
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFFFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * 0.12
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _paintDrive(Canvas canvas, Size size) {
    final p1 = Path()
      ..moveTo(size.width * 0.35, size.height * 0.14)
      ..lineTo(size.width * 0.65, size.height * 0.14)
      ..lineTo(size.width * 0.90, size.height * 0.60)
      ..lineTo(size.width * 0.62, size.height * 0.60)
      ..close();
    final p2 = Path()
      ..moveTo(size.width * 0.35, size.height * 0.14)
      ..lineTo(size.width * 0.10, size.height * 0.62)
      ..lineTo(size.width * 0.24, size.height * 0.86)
      ..lineTo(size.width * 0.49, size.height * 0.40)
      ..close();
    final p3 = Path()
      ..moveTo(size.width * 0.24, size.height * 0.86)
      ..lineTo(size.width * 0.76, size.height * 0.86)
      ..lineTo(size.width * 0.90, size.height * 0.60)
      ..lineTo(size.width * 0.38, size.height * 0.60)
      ..close();
    canvas.drawPath(p1, Paint()..color = const Color(0xFFFBBC05));
    canvas.drawPath(p2, Paint()..color = const Color(0xFF34A853));
    canvas.drawPath(p3, Paint()..color = const Color(0xFF4285F4));
  }

  void _paintGmail(Canvas canvas, Size size) {
    final stroke = size.width * 0.15;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawLine(
      Offset(size.width * 0.16, size.height * 0.76),
      Offset(size.width * 0.16, size.height * 0.26),
      paint..color = const Color(0xFF4285F4),
    );
    canvas.drawLine(
      Offset(size.width * 0.84, size.height * 0.76),
      Offset(size.width * 0.84, size.height * 0.26),
      paint..color = const Color(0xFF34A853),
    );
    final vPath = Path()
      ..moveTo(size.width * 0.16, size.height * 0.26)
      ..lineTo(size.width * 0.50, size.height * 0.56)
      ..lineTo(size.width * 0.84, size.height * 0.26);
    canvas.drawPath(vPath, paint..color = const Color(0xFFEA4335));
  }

  void _paintOneDrive(Canvas canvas, Size size) {
    final basePaint = Paint()..color = const Color(0xFF0078D4);
    final lightPaint = Paint()..color = const Color(0xFF28A8EA);
    canvas.drawCircle(
      Offset(size.width * 0.36, size.height * 0.56),
      size.width * 0.24,
      basePaint,
    );
    canvas.drawCircle(
      Offset(size.width * 0.58, size.height * 0.44),
      size.width * 0.26,
      lightPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          size.width * 0.16,
          size.height * 0.52,
          size.width * 0.70,
          size.height * 0.28,
        ),
        Radius.circular(size.width * 0.14),
      ),
      lightPaint,
    );
  }

  void _paintMicrosoftTodo(Canvas canvas, Size size) {
    final checkPaint = Paint()
      ..color = const Color(0xFF2564CF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.18
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(size.width * 0.18, size.height * 0.52)
      ..lineTo(size.width * 0.40, size.height * 0.74)
      ..lineTo(size.width * 0.82, size.height * 0.28);
    canvas.drawPath(path, checkPaint);
  }

  void _paintGemini(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.44;
    final path = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r)
      ..close();
    final shader = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF4285F4), Color(0xFF9B72CB), Color(0xFF34A853)],
    ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawPath(path, Paint()..shader = shader);
  }

  void _paintLocalAi(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(size.width * 0.24)),
      Paint()..color = const Color(0xFF6E5BB8),
    );
    canvas.drawCircle(
      Offset(size.width / 2, size.height / 2),
      size.width * 0.24,
      Paint()..color = const Color(0xFFFFC48A),
    );
  }

  @override
  bool shouldRepaint(_BrandPainter oldDelegate) => oldDelegate.kind != kind;
}
