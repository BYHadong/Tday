import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tday/theme/tday_theme.dart';

void main() {
  group('TdayTheme matches Figma tokens', () {
    test('light ColorScheme uses sky primary', () {
      final cs = TdayTheme.light.colorScheme;
      expect(cs.brightness, Brightness.light);
      expect(cs.primary, const Color(0xFF0B7FC0));
      expect(cs.primaryContainer, const Color(0xFFD3EEFC));
      expect(cs.surface, const Color(0xFFF7FAFD));
      expect(TdayTheme.light.useMaterial3, isTrue);
    });

    test('dark ColorScheme', () {
      final cs = TdayTheme.dark.colorScheme;
      expect(cs.brightness, Brightness.dark);
      expect(cs.primary, const Color(0xFF8CCFF5));
      expect(cs.surface, const Color(0xFF0F1418));
    });

    test('selection indicators use primaryContainer (sky)', () {
      final t = TdayTheme.light;
      expect(
        t.navigationBarTheme.indicatorColor,
        t.colorScheme.primaryContainer,
      );
      expect(
        t.navigationDrawerTheme.indicatorColor,
        t.colorScheme.primaryContainer,
      );
      expect(t.chipTheme.selectedColor, t.colorScheme.primaryContainer);
    });

    test('TdayColors extension is registered for both modes', () {
      expect(
        TdayTheme.light.extension<TdayColors>()!.peach,
        const Color(0xFFFFE6C7),
      );
      expect(
        TdayTheme.dark.extension<TdayColors>()!.peach,
        const Color(0xFF5A3D12),
      );
      expect(TdayColors.light.pastel(TdayTone.mint), const Color(0xFFCFF3E8));
      expect(TdayColors.light.authoringHeaderBg, const Color(0xFFFFFFFF));
      expect(TdayColors.dark.authoringHeaderBg, const Color(0xFF161E27));
      expect(TdayColors.light.heroGradientStart, const Color(0xFF0B7FC0));
      expect(TdayColors.light.destructiveBg, const Color(0xFFFFE1DE));
      expect(TdayColors.light.shieldBg, const Color(0xFFE6F8F2));
      expect(
        TdayColors.light.lerp(TdayColors.dark, 0.5).authoringCardBg,
        Color.lerp(const Color(0xFFFFFFFF), const Color(0xFF19222C), 0.5),
      );
      expect(
        TdayColors.light.lerp(TdayColors.dark, 0.5).heroGradientStart,
        Color.lerp(const Color(0xFF0B7FC0), const Color(0xFF0E8AD0), 0.5),
      );
    });

    test('type scale follows Figma (Noto Sans KR)', () {
      final tt = TdayTheme.light.textTheme;
      expect(tt.titleLarge!.fontSize, 22);
      expect(tt.bodyMedium!.fontSize, 14);
      expect(tt.labelSmall!.fontSize, 11);
      expect(tt.headlineSmall!.fontWeight, FontWeight.w700);
      expect(tt.bodyLarge!.fontFamily, TdayTypography.fontFamily);
      expect(TdayTypography.numberLarge.fontFeatures, isNotEmpty);
    });

    test('KRDS-aligned radii and 8px segmented/nav/card shapes', () {
      expect(TdayRadius.xs, 4);
      expect(TdayRadius.sm, 6);
      expect(TdayRadius.md, 8);
      expect(TdayRadius.lg, 12);
      expect(TdayRadius.xl, 16);
      final t = TdayTheme.light;
      final navShape =
          t.navigationBarTheme.indicatorShape as RoundedRectangleBorder;
      expect(navShape.borderRadius, BorderRadius.circular(TdayRadius.md));
      final cardShape = t.cardTheme.shape as RoundedRectangleBorder;
      expect(cardShape.borderRadius, BorderRadius.circular(TdayRadius.lg));
    });
  });
}
