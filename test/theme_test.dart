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
      expect(TdayColors.light.authoringHeaderBg, const Color(0xFF0B7FC0));
      expect(TdayColors.dark.authoringHeaderBg, const Color(0xFF0A4F78));
      expect(
        TdayColors.light.lerp(TdayColors.dark, 0.5).authoringCardBg,
        Color.lerp(const Color(0xFFFFFFFF), const Color(0xFF14191F), 0.5),
      );
    });

    test('type scale follows Figma (Noto Sans KR)', () {
      final tt = TdayTheme.light.textTheme;
      expect(tt.titleLarge!.fontSize, 22);
      expect(tt.bodyMedium!.fontSize, 14);
      expect(tt.labelSmall!.fontSize, 11);
      expect(tt.bodyLarge!.fontFamily, TdayTypography.fontFamily);
      expect(TdayTypography.numberLarge.fontFeatures, isNotEmpty);
    });
  });
}
