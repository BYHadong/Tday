import 'package:material_ui/material_ui.dart';

/// Figma `M3 Shape & Space` 변수 — radius.
abstract final class TdayRadius {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 28;
  static const double full = 999;
}

/// Figma `M3 Shape & Space` 변수 — 8pt 그리드 spacing.
abstract final class TdaySpace {
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s24 = 24;
  static const double s32 = 32;

  /// Bottom padding at the end of a scrolling screen, so the last item does
  /// not sit flush against the navigation bar.
  static const double listBottom = 32;
}

/// Figma 텍스트 스타일(M3 type scale) — Noto Sans KR.
///
/// 폰트 파일이 번들되지 않은 경우 플랫폼 기본 폰트로 대체됩니다.
abstract final class TdayTypography {
  static const String fontFamily = 'NotoSansKR';

  static const FontWeight _regular = FontWeight.w400;
  static const FontWeight _medium = FontWeight.w500;
  static const FontWeight _bold = FontWeight.w700;

  static TextStyle _s(
    double size,
    double lineHeight,
    FontWeight weight, [
    double letterSpacing = 0,
  ]) => TextStyle(
    fontFamily: fontFamily,
    fontSize: size,
    height: lineHeight / size,
    fontWeight: weight,
    letterSpacing: letterSpacing,
  );

  /// Figma: Display/Small ~ Label/Small 와 동일한 크기/행간/굵기.
  static final TextTheme textTheme = TextTheme(
    displayLarge: _s(57, 64, _regular),
    displayMedium: _s(45, 52, _regular),
    displaySmall: _s(36, 44, _regular),
    headlineLarge: _s(32, 40, _medium),
    headlineMedium: _s(28, 36, _medium),
    headlineSmall: _s(24, 32, _medium),
    titleLarge: _s(22, 28, _medium),
    titleMedium: _s(16, 24, _medium),
    titleSmall: _s(14, 20, _medium, 0.1),
    bodyLarge: _s(16, 24, _regular),
    bodyMedium: _s(14, 20, _regular, 0.1),
    bodySmall: _s(12, 16, _regular, 0.1),
    labelLarge: _s(14, 20, _medium, 0.1),
    labelMedium: _s(12, 16, _medium, 0.1),
    labelSmall: _s(11, 16, _medium, 0.1),
  );

  /// Figma: Number/Large — 금액·시간 강조 (고정폭 숫자).
  static final TextStyle numberLarge = _s(28, 36, _bold).tabular;

  /// Figma: Number/Medium — 리스트 금액 등 (고정폭 숫자).
  static final TextStyle numberMedium = _s(16, 24, _bold).tabular;
}

extension TdayTextStyleX on TextStyle {
  /// 금액/시간 숫자에 필수인 고정폭 숫자(tabular-nums).
  TextStyle get tabular =>
      copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
}
