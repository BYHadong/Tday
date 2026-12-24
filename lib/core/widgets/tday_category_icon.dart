import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../theme/tday_theme.dart' hide TdayTone;
import '../domain/domain.dart';
import '../services/custom_icon_processor.dart';

/// Metadata for a bespoke vector category icon.
class TdayCategoryIconSpec {
  const TdayCategoryIconSpec({required this.key, required this.labelKo});

  final String key;
  final String labelKo;
}

/// Catalog of all 16 Tday category icon specs and alias/fallback resolution.
abstract final class TdayCategoryIconCatalog {
  static const List<TdayCategoryIconSpec> all = [
    TdayCategoryIconSpec(key: 'work', labelKo: '업무'),
    TdayCategoryIconSpec(key: 'menu_book', labelKo: '학습'),
    TdayCategoryIconSpec(key: 'fitness_center', labelKo: '운동'),
    TdayCategoryIconSpec(key: 'bedtime', labelKo: '수면'),
    TdayCategoryIconSpec(key: 'restaurant', labelKo: '식사'),
    TdayCategoryIconSpec(key: 'local_cafe', labelKo: '카페'),
    TdayCategoryIconSpec(key: 'autorenew', labelKo: '구독'),
    TdayCategoryIconSpec(key: 'directions_transit', labelKo: '교통'),
    TdayCategoryIconSpec(key: 'shopping', labelKo: '쇼핑'),
    TdayCategoryIconSpec(key: 'medical', labelKo: '의료'),
    TdayCategoryIconSpec(key: 'leisure', labelKo: '여가'),
    TdayCategoryIconSpec(key: 'home', labelKo: '주거'),
    TdayCategoryIconSpec(key: 'finance', labelKo: '금융'),
    TdayCategoryIconSpec(key: 'social', labelKo: '모임'),
    TdayCategoryIconSpec(key: 'pet', labelKo: '반려'),
    TdayCategoryIconSpec(key: 'gamepad', labelKo: '게임'),
    TdayCategoryIconSpec(key: 'code', labelKo: '개발'),
    TdayCategoryIconSpec(key: 'music', labelKo: '음악'),
    TdayCategoryIconSpec(key: 'movie', labelKo: '영상'),
    TdayCategoryIconSpec(key: 'school', labelKo: '학교'),
    TdayCategoryIconSpec(key: 'flight', labelKo: '여행'),
    TdayCategoryIconSpec(key: 'car', labelKo: '차량'),
    TdayCategoryIconSpec(key: 'bike', labelKo: '자전거'),
    TdayCategoryIconSpec(key: 'wellness', labelKo: '휴식'),
    TdayCategoryIconSpec(key: 'cooking', labelKo: '요리'),
    TdayCategoryIconSpec(key: 'cleaning', labelKo: '청소'),
    TdayCategoryIconSpec(key: 'gift_box', labelKo: '선물'),
    TdayCategoryIconSpec(key: 'camera', labelKo: '사진'),
    TdayCategoryIconSpec(key: 'meeting', labelKo: '회의'),
    TdayCategoryIconSpec(key: 'star', labelKo: '중요'),
    TdayCategoryIconSpec(key: 'brush', labelKo: '취미'),
    TdayCategoryIconSpec(key: 'label', labelKo: '기타'),
  ];

  static const Map<String, String> _aliases = {
    'study': 'menu_book',
    'fitness': 'fitness_center',
    'sleep': 'bedtime',
    'food': 'restaurant',
    'coffee': 'local_cafe',
    'subscription': 'autorenew',
    'transport': 'directions_transit',
    'health': 'medical',
    'culture': 'leisure',
    'living': 'home',
    'saving': 'finance',
    'gift': 'social',
    'etc': 'label',
  };

  /// Resolves [iconName] (with alias & Korean [categoryName] fallback) to one of the 16 canonical keys.
  static String resolveKey(String iconName, {String? categoryName}) {
    final normalized = iconName.trim().toLowerCase();
    for (final spec in all) {
      if (spec.key == normalized) return spec.key;
    }
    final aliased = _aliases[normalized];
    if (aliased != null) return aliased;

    final name = (categoryName ?? '').trim();
    if (name.isNotEmpty) {
      if (name.contains('업무') || name.contains('회의')) return 'work';
      if (name.contains('학습') || name.contains('공부') || name.contains('독서')) {
        return 'menu_book';
      }
      if (name.contains('운동') || name.contains('헬스')) return 'fitness_center';
      if (name.contains('수면') || name.contains('취침')) return 'bedtime';
      if (name.contains('식사') || name.contains('음식') || name.contains('외식')) {
        return 'restaurant';
      }
      if (name.contains('카페') || name.contains('커피')) return 'local_cafe';
      if (name.contains('구독') || name.contains('정기')) return 'autorenew';
      if (name.contains('교통') || name.contains('지하철') || name.contains('버스')) {
        return 'directions_transit';
      }
      if (name.contains('쇼핑') || name.contains('구매')) return 'shopping';
      if (name.contains('의료') || name.contains('병원') || name.contains('약')) {
        return 'medical';
      }
      if (name.contains('여가') || name.contains('문화') || name.contains('영화')) {
        return 'leisure';
      }
      if (name.contains('주거') || name.contains('생활') || name.contains('집')) {
        return 'home';
      }
      if (name.contains('금융') || name.contains('저축') || name.contains('은행')) {
        return 'finance';
      }
      if (name.contains('모임') || name.contains('선물') || name.contains('약속')) {
        return 'social';
      }
      if (name.contains('반려') || name.contains('강아지') || name.contains('고양이')) {
        return 'pet';
      }
    }
    return 'label';
  }
}

/// Custom vector-illustrated category icon with clean rounded geometric stroke and duotone accent fill.
class TdayCategoryIcon extends StatelessWidget {
  const TdayCategoryIcon({
    super.key,
    required this.iconName,
    this.categoryName,
    this.size = 18,
    this.color,
    this.accentColor,
  });

  final String iconName;
  final String? categoryName;
  final double size;
  final Color? color;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strokeColor = color ?? cs.onSurface;
    final fillColor = accentColor ?? strokeColor.withValues(alpha: 0.22);
    final resolvedKey = TdayCategoryIconCatalog.resolveKey(
      iconName,
      categoryName: categoryName,
    );

    if (iconName.trim().startsWith('custom:')) {
      final file = CustomCategoryIconRegistry.resolveFile(iconName.trim());
      if (file != null && file.existsSync()) {
        return SizedBox(
          width: size,
          height: size,
          child: Image.file(
            file,
            width: size,
            height: size,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => SizedBox(
              width: size,
              height: size,
              child: CustomPaint(
                painter: _TdayCategoryIconPainter(
                  iconKey: 'label',
                  strokeColor: strokeColor,
                  accentColor: fillColor,
                ),
              ),
            ),
          ),
        );
      }
    }

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _TdayCategoryIconPainter(
          iconKey: resolvedKey,
          strokeColor: strokeColor,
          accentColor: fillColor,
        ),
      ),
    );
  }
}

/// Pastel circular/rounded avatar badge housing a [TdayCategoryIcon].
class TdayCategoryBadgeAvatar extends StatelessWidget {
  const TdayCategoryBadgeAvatar({
    super.key,
    required this.tone,
    required this.iconName,
    this.categoryName,
    this.size = 36,
  });

  final TdayTone tone;
  final String iconName;
  final String? categoryName;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final bg = switch (tone) {
      TdayTone.sky => tday.sky,
      TdayTone.mint => tday.mint,
      TdayTone.lavender => tday.lavender,
      TdayTone.peach => tday.peach,
      TdayTone.pink => tday.pink,
      TdayTone.lemon => tday.lemon,
      TdayTone.coral => tday.coral,
    };

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      alignment: Alignment.center,
      child: TdayCategoryIcon(
        iconName: iconName,
        categoryName: categoryName,
        size: size * 0.54,
        color: tday.onPastel,
        accentColor: tday.onPastel.withValues(alpha: 0.18),
      ),
    );
  }
}

class _TdayCategoryIconPainter extends CustomPainter {
  const _TdayCategoryIconPainter({
    required this.iconKey,
    required this.strokeColor,
    required this.accentColor,
  });

  final String iconKey;
  final Color strokeColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 24.0;
    canvas.save();
    canvas.scale(s, s);

    final stroke = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fill = Paint()
      ..color = accentColor
      ..style = PaintingStyle.fill;

    switch (iconKey) {
      case 'work':
        final body = RRect.fromRectAndRadius(
          const Rect.fromLTWH(3.5, 7.5, 17, 12.5),
          const Radius.circular(3),
        );
        canvas.drawRRect(body, fill);
        canvas.drawRRect(body, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(8.5, 7.5)
            ..lineTo(8.5, 5.5)
            ..quadraticBezierTo(8.5, 4.5, 9.5, 4.5)
            ..lineTo(14.5, 4.5)
            ..quadraticBezierTo(15.5, 4.5, 15.5, 5.5)
            ..lineTo(15.5, 7.5),
          stroke,
        );
        canvas.drawLine(
          const Offset(3.5, 12.5),
          const Offset(20.5, 12.5),
          stroke,
        );

      case 'menu_book':
        final left = Path()
          ..moveTo(12, 6.5)
          ..quadraticBezierTo(8, 4.5, 3.5, 6)
          ..lineTo(3.5, 18.5)
          ..quadraticBezierTo(8, 17, 12, 19)
          ..close();
        final right = Path()
          ..moveTo(12, 6.5)
          ..quadraticBezierTo(16, 4.5, 20.5, 6)
          ..lineTo(20.5, 18.5)
          ..quadraticBezierTo(16, 17, 12, 19)
          ..close();
        canvas.drawPath(left, fill);
        canvas.drawPath(left, stroke);
        canvas.drawPath(right, stroke);

      case 'fitness_center':
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3.5, 7.5, 3.5, 9),
            const Radius.circular(1.5),
          ),
          fill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(17, 7.5, 3.5, 9),
            const Radius.circular(1.5),
          ),
          fill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3.5, 7.5, 3.5, 9),
            const Radius.circular(1.5),
          ),
          stroke,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(17, 7.5, 3.5, 9),
            const Radius.circular(1.5),
          ),
          stroke,
        );
        canvas.drawLine(const Offset(7, 12), const Offset(17, 12), stroke);

      case 'bedtime':
        // Headboard, footboard, mattress, and pillow (24x24 bed icon).
        canvas.drawLine(
          const Offset(3.5, 6.5),
          const Offset(3.5, 18.5),
          stroke,
        );
        canvas.drawLine(
          const Offset(20.5, 11.5),
          const Offset(20.5, 18.5),
          stroke,
        );
        canvas.drawLine(const Offset(3.5, 16), const Offset(20.5, 16), stroke);
        final mattress = RRect.fromRectAndCorners(
          const Rect.fromLTWH(3.5, 11.5, 17, 4.5),
          topLeft: const Radius.circular(1),
          topRight: const Radius.circular(2.5),
        );
        canvas.drawRRect(mattress, fill);
        canvas.drawRRect(mattress, stroke);
        final pillow = RRect.fromRectAndRadius(
          const Rect.fromLTWH(5.2, 8.8, 4.6, 2.7),
          const Radius.circular(1.2),
        );
        canvas.drawRRect(pillow, fill);
        canvas.drawRRect(pillow, stroke);

      case 'restaurant':
        canvas.drawCircle(const Offset(12, 12.5), 6.5, fill);
        canvas.drawCircle(const Offset(12, 12.5), 6.5, stroke);
        canvas.drawLine(const Offset(5.5, 5), const Offset(5.5, 19), stroke);
        canvas.drawLine(const Offset(18.5, 5), const Offset(18.5, 19), stroke);

      case 'local_cafe':
        final cup = RRect.fromRectAndCorners(
          const Rect.fromLTWH(5, 8.5, 11, 9.5),
          bottomLeft: const Radius.circular(4.5),
          bottomRight: const Radius.circular(4.5),
        );
        canvas.drawRRect(cup, fill);
        canvas.drawRRect(cup, stroke);
        canvas.drawArc(
          const Rect.fromLTWH(15, 10, 4, 5),
          -math.pi / 2,
          math.pi,
          false,
          stroke,
        );
        canvas.drawLine(const Offset(8.5, 4.5), const Offset(8.5, 6.5), stroke);
        canvas.drawLine(
          const Offset(12.5, 4.5),
          const Offset(12.5, 6.5),
          stroke,
        );

      case 'autorenew':
        canvas.drawCircle(const Offset(12, 12), 6.5, fill);
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(12, 12), radius: 7),
          0.3,
          2.2,
          false,
          stroke,
        );
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(12, 12), radius: 7),
          3.4,
          2.2,
          false,
          stroke,
        );

      case 'directions_transit':
        final bus = RRect.fromRectAndRadius(
          const Rect.fromLTWH(5.5, 4.5, 13, 13.5),
          const Radius.circular(3.5),
        );
        canvas.drawRRect(bus, fill);
        canvas.drawRRect(bus, stroke);
        canvas.drawLine(
          const Offset(5.5, 11.5),
          const Offset(18.5, 11.5),
          stroke,
        );
        canvas.drawCircle(const Offset(8.5, 15), 1, stroke);
        canvas.drawCircle(const Offset(15.5, 15), 1, stroke);
        canvas.drawLine(const Offset(7.5, 18), const Offset(6, 20), stroke);
        canvas.drawLine(const Offset(16.5, 18), const Offset(18, 20), stroke);

      case 'shopping':
        final bag = RRect.fromRectAndRadius(
          const Rect.fromLTWH(5, 8, 14, 11.5),
          const Radius.circular(3),
        );
        canvas.drawRRect(bag, fill);
        canvas.drawRRect(bag, stroke);
        canvas.drawArc(
          const Rect.fromLTWH(8.5, 4.5, 7, 7),
          math.pi,
          math.pi,
          false,
          stroke,
        );

      case 'medical':
        final box = RRect.fromRectAndRadius(
          const Rect.fromLTWH(4.5, 4.5, 15, 15),
          const Radius.circular(4),
        );
        canvas.drawRRect(box, fill);
        canvas.drawRRect(box, stroke);
        canvas.drawLine(const Offset(12, 8.5), const Offset(12, 15.5), stroke);
        canvas.drawLine(const Offset(8.5, 12), const Offset(15.5, 12), stroke);

      case 'leisure':
        final ticket = RRect.fromRectAndRadius(
          const Rect.fromLTWH(4, 6.5, 16, 11),
          const Radius.circular(3),
        );
        canvas.drawRRect(ticket, fill);
        canvas.drawRRect(ticket, stroke);
        canvas.drawCircle(const Offset(12, 12), 2.5, stroke);

      case 'home':
        final house = Path()
          ..moveTo(4.5, 11)
          ..lineTo(12, 4.5)
          ..lineTo(19.5, 11)
          ..lineTo(19.5, 19)
          ..lineTo(4.5, 19)
          ..close();
        canvas.drawPath(house, fill);
        canvas.drawPath(house, stroke);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(10, 13.5, 4, 5.5),
            const Radius.circular(1),
          ),
          stroke,
        );

      case 'finance':
        canvas.drawCircle(const Offset(12, 12), 7.5, fill);
        canvas.drawCircle(const Offset(12, 12), 7.5, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(8.5, 9.5)
            ..lineTo(10.2, 15)
            ..lineTo(12, 10.5)
            ..lineTo(13.8, 15)
            ..lineTo(15.5, 9.5),
          stroke,
        );

      case 'social':
        canvas.drawCircle(const Offset(9, 9.5), 3, fill);
        canvas.drawCircle(const Offset(9, 9.5), 3, stroke);
        canvas.drawCircle(const Offset(15.5, 10), 2.5, stroke);
        canvas.drawArc(
          const Rect.fromLTWH(4, 14.5, 10, 6),
          math.pi,
          math.pi,
          false,
          stroke,
        );
        canvas.drawArc(
          const Rect.fromLTWH(12.5, 15, 7.5, 5),
          math.pi,
          math.pi,
          false,
          stroke,
        );

      case 'pet':
        canvas.drawOval(const Rect.fromLTWH(7.5, 11.5, 9, 7.5), fill);
        canvas.drawOval(const Rect.fromLTWH(7.5, 11.5, 9, 7.5), stroke);
        canvas.drawCircle(const Offset(7, 8.5), 1.4, stroke);
        canvas.drawCircle(const Offset(10.5, 6.5), 1.4, stroke);
        canvas.drawCircle(const Offset(13.5, 6.5), 1.4, stroke);
        canvas.drawCircle(const Offset(17, 8.5), 1.4, stroke);

      case 'gamepad':
        final pad = RRect.fromRectAndRadius(
          const Rect.fromLTWH(3.5, 7.5, 17, 9.5),
          const Radius.circular(4.5),
        );
        canvas.drawRRect(pad, fill);
        canvas.drawRRect(pad, stroke);
        canvas.drawLine(
          const Offset(6.5, 12.2),
          const Offset(10.5, 12.2),
          stroke,
        );
        canvas.drawLine(
          const Offset(8.5, 10.2),
          const Offset(8.5, 14.2),
          stroke,
        );
        canvas.drawCircle(const Offset(15.2, 11), 0.9, stroke);
        canvas.drawCircle(const Offset(17.4, 13.2), 0.9, stroke);

      case 'code':
        canvas.drawPath(
          Path()
            ..moveTo(8.5, 7.5)
            ..lineTo(4, 12)
            ..lineTo(8.5, 16.5),
          stroke,
        );
        canvas.drawPath(
          Path()
            ..moveTo(15.5, 7.5)
            ..lineTo(20, 12)
            ..lineTo(15.5, 16.5),
          stroke,
        );
        canvas.drawLine(const Offset(13.5, 6), const Offset(10.5, 18), stroke);

      case 'music':
        canvas.drawCircle(const Offset(7.5, 17.5), 2.5, fill);
        canvas.drawCircle(const Offset(7.5, 17.5), 2.5, stroke);
        canvas.drawCircle(const Offset(16.5, 15.5), 2.5, fill);
        canvas.drawCircle(const Offset(16.5, 15.5), 2.5, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(10, 17.5)
            ..lineTo(10, 6.5)
            ..lineTo(19, 4.5)
            ..lineTo(19, 15.5),
          stroke,
        );

      case 'movie':
        final frame = RRect.fromRectAndRadius(
          const Rect.fromLTWH(3.5, 5.5, 17, 13),
          const Radius.circular(2.5),
        );
        canvas.drawRRect(frame, fill);
        canvas.drawRRect(frame, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(10, 9)
            ..lineTo(15.5, 12)
            ..lineTo(10, 15)
            ..close(),
          stroke,
        );

      case 'school':
        final cap = Path()
          ..moveTo(12, 5.5)
          ..lineTo(21, 9.5)
          ..lineTo(12, 13.5)
          ..lineTo(3, 9.5)
          ..close();
        canvas.drawPath(cap, fill);
        canvas.drawPath(cap, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(6.5, 11.2)
            ..lineTo(6.5, 16.5)
            ..quadraticBezierTo(12, 19.5, 17.5, 16.5)
            ..lineTo(17.5, 11.2),
          stroke,
        );

      case 'flight':
        canvas.drawPath(
          Path()
            ..moveTo(12, 3.5)
            ..lineTo(12, 20.5)
            ..moveTo(4.5, 13)
            ..lineTo(12, 9.5)
            ..lineTo(19.5, 13)
            ..moveTo(9, 19)
            ..lineTo(12, 17.5)
            ..lineTo(15, 19),
          stroke,
        );

      case 'car':
        final body = RRect.fromRectAndRadius(
          const Rect.fromLTWH(4, 10.5, 16, 6),
          const Radius.circular(2),
        );
        canvas.drawRRect(body, fill);
        canvas.drawRRect(body, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(6.5, 10.5)
            ..lineTo(8.5, 6.5)
            ..lineTo(15.5, 6.5)
            ..lineTo(17.5, 10.5),
          stroke,
        );
        canvas.drawCircle(const Offset(7.5, 16.8), 1.6, stroke);
        canvas.drawCircle(const Offset(16.5, 16.8), 1.6, stroke);

      case 'bike':
        canvas.drawCircle(const Offset(6.5, 16.5), 3.2, stroke);
        canvas.drawCircle(const Offset(17.5, 16.5), 3.2, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(6.5, 16.5)
            ..lineTo(11, 10)
            ..lineTo(16, 10)
            ..lineTo(17.5, 16.5)
            ..moveTo(11, 10)
            ..lineTo(13, 16.5),
          stroke,
        );

      case 'wellness':
        canvas.drawOval(const Rect.fromLTWH(8.5, 5, 7, 13), fill);
        canvas.drawOval(const Rect.fromLTWH(8.5, 5, 7, 13), stroke);
        canvas.drawArc(
          const Rect.fromLTWH(4.5, 8.5, 7.5, 9),
          math.pi * 0.4,
          math.pi * 1.1,
          false,
          stroke,
        );
        canvas.drawArc(
          const Rect.fromLTWH(12, 8.5, 7.5, 9),
          -math.pi * 0.5,
          math.pi * 1.1,
          false,
          stroke,
        );

      case 'cooking':
        final pot = RRect.fromRectAndRadius(
          const Rect.fromLTWH(5, 10.5, 14, 8.5),
          const Radius.circular(2.5),
        );
        canvas.drawRRect(pot, fill);
        canvas.drawRRect(pot, stroke);
        canvas.drawLine(
          const Offset(3.5, 10.5),
          const Offset(20.5, 10.5),
          stroke,
        );
        canvas.drawLine(const Offset(9, 6), const Offset(9, 8.2), stroke);
        canvas.drawLine(const Offset(12, 5), const Offset(12, 8.2), stroke);
        canvas.drawLine(const Offset(15, 6), const Offset(15, 8.2), stroke);

      case 'cleaning':
        canvas.drawLine(const Offset(15.5, 4), const Offset(9.5, 14), stroke);
        final brushHead = Path()
          ..moveTo(6.5, 13)
          ..lineTo(12.5, 16)
          ..lineTo(10, 20)
          ..lineTo(4, 17)
          ..close();
        canvas.drawPath(brushHead, fill);
        canvas.drawPath(brushHead, stroke);

      case 'gift_box':
        final box = RRect.fromRectAndRadius(
          const Rect.fromLTWH(4.5, 9.5, 15, 10),
          const Radius.circular(2),
        );
        canvas.drawRRect(box, fill);
        canvas.drawRRect(box, stroke);
        canvas.drawLine(const Offset(12, 9.5), const Offset(12, 19.5), stroke);
        canvas.drawLine(
          const Offset(4.5, 13.5),
          const Offset(19.5, 13.5),
          stroke,
        );
        canvas.drawCircle(const Offset(9.5, 7.5), 2, stroke);
        canvas.drawCircle(const Offset(14.5, 7.5), 2, stroke);

      case 'camera':
        final cam = RRect.fromRectAndRadius(
          const Rect.fromLTWH(3.5, 7.5, 17, 12),
          const Radius.circular(2.5),
        );
        canvas.drawRRect(cam, fill);
        canvas.drawRRect(cam, stroke);
        canvas.drawCircle(const Offset(12, 13.5), 3.2, stroke);
        canvas.drawLine(const Offset(9, 7.5), const Offset(10.5, 5.5), stroke);
        canvas.drawLine(
          const Offset(10.5, 5.5),
          const Offset(13.5, 5.5),
          stroke,
        );
        canvas.drawLine(const Offset(13.5, 5.5), const Offset(15, 7.5), stroke);

      case 'meeting':
        final bubble = RRect.fromRectAndRadius(
          const Rect.fromLTWH(4, 5.5, 16, 11.5),
          const Radius.circular(3),
        );
        canvas.drawRRect(bubble, fill);
        canvas.drawRRect(bubble, stroke);
        canvas.drawLine(const Offset(8, 10), const Offset(16, 10), stroke);
        canvas.drawLine(const Offset(8, 13), const Offset(13, 13), stroke);

      case 'star':
        final star = Path()
          ..moveTo(12, 4)
          ..lineTo(14.3, 9.2)
          ..lineTo(20, 9.8)
          ..lineTo(15.6, 13.5)
          ..lineTo(16.9, 19.2)
          ..lineTo(12, 16.2)
          ..lineTo(7.1, 19.2)
          ..lineTo(8.4, 13.5)
          ..lineTo(4, 9.8)
          ..lineTo(9.7, 9.2)
          ..close();
        canvas.drawPath(star, fill);
        canvas.drawPath(star, stroke);

      case 'brush':
        final palette = Path()
          ..moveTo(15.5, 5.5)
          ..lineTo(18.5, 8.5)
          ..lineTo(10, 17)
          ..lineTo(6, 18)
          ..lineTo(7, 14)
          ..close();
        canvas.drawPath(palette, fill);
        canvas.drawPath(palette, stroke);

      case 'label':
      default:
        final tag = Path()
          ..moveTo(4.5, 5.5)
          ..lineTo(12.5, 5.5)
          ..lineTo(19.5, 12.5)
          ..lineTo(12.5, 19.5)
          ..lineTo(4.5, 12.5)
          ..close();
        canvas.drawPath(tag, fill);
        canvas.drawPath(tag, stroke);
        canvas.drawCircle(const Offset(8.5, 9.5), 1.2, stroke);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_TdayCategoryIconPainter oldDelegate) =>
      oldDelegate.iconKey != iconKey ||
      oldDelegate.strokeColor != strokeColor ||
      oldDelegate.accentColor != accentColor;
}
