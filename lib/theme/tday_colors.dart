import 'package:material_ui/material_ui.dart';

/// Tday 컬러 토큰 — Figma `M3 Color` 변수 컬렉션(Light/Dark)과 1:1 대응.
///
/// Primary는 하늘색(Sky), 보조/3차 색은 파스텔 계열.
/// 원본: figma-design 브랜치 `design/figma/tokens.json`.
abstract final class TdayColorSchemes {
  static const ColorScheme light = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF0B7FC0),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFD3EEFC),
    onPrimaryContainer: Color(0xFF00344F),
    secondary: Color(0xFF2F7D6D),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFCFF3E8),
    onSecondaryContainer: Color(0xFF0B3B33),
    tertiary: Color(0xFF6E5BB8),
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFFE7E0FB),
    onTertiaryContainer: Color(0xFF2A1C5C),
    error: Color(0xFFBA1A1A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFFDCD8),
    onErrorContainer: Color(0xFF5C0B07),
    surface: Color(0xFFF7FAFD),
    onSurface: Color(0xFF171C20),
    onSurfaceVariant: Color(0xFF41484D),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF1F6FA),
    surfaceContainer: Color(0xFFEAF1F7),
    surfaceContainerHigh: Color(0xFFE3ECF3),
    surfaceContainerHighest: Color(0xFFDCE6EE),
    outline: Color(0xFF71787E),
    outlineVariant: Color(0xFFC8D0D7),
    inverseSurface: Color(0xFF2C3135),
    onInverseSurface: Color(0xFFEDF1F5),
    inversePrimary: Color(0xFF8CCFF5),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    surfaceTint: Color(0xFF0B7FC0),
  );

  static const ColorScheme dark = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFF8CCFF5),
    onPrimary: Color(0xFF00344F),
    primaryContainer: Color(0xFF004C71),
    onPrimaryContainer: Color(0xFFD3EEFC),
    secondary: Color(0xFF9FD8C8),
    onSecondary: Color(0xFF00382E),
    secondaryContainer: Color(0xFF1D5045),
    onSecondaryContainer: Color(0xFFCFF3E8),
    tertiary: Color(0xFFCBBEFF),
    onTertiary: Color(0xFF35266E),
    tertiaryContainer: Color(0xFF4C3F8A),
    onTertiaryContainer: Color(0xFFE7E0FB),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
    errorContainer: Color(0xFF93000A),
    onErrorContainer: Color(0xFFFFDAD6),
    surface: Color(0xFF0F1418),
    onSurface: Color(0xFFDEE3E8),
    onSurfaceVariant: Color(0xFFC1C7CE),
    surfaceContainerLowest: Color(0xFF0A0F12),
    surfaceContainerLow: Color(0xFF171C20),
    surfaceContainer: Color(0xFF1B2024),
    surfaceContainerHigh: Color(0xFF252B2F),
    surfaceContainerHighest: Color(0xFF30363A),
    outline: Color(0xFF8B9298),
    outlineVariant: Color(0xFF41484D),
    inverseSurface: Color(0xFFDEE3E8),
    onInverseSurface: Color(0xFF2C3135),
    inversePrimary: Color(0xFF0B7FC0),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    surfaceTint: Color(0xFF8CCFF5),
  );
}

/// ColorScheme에 없는 Tday 전용 색 — 카테고리 Pill 파스텔, 시맨틱(성공/경고), 차트.
///
/// 사용: `Theme.of(context).extension<TdayColors>()!` 또는 `context.tdayColors`.
@immutable
class TdayColors extends ThemeExtension<TdayColors> {
  const TdayColors({
    required this.sky,
    required this.mint,
    required this.lavender,
    required this.peach,
    required this.pink,
    required this.lemon,
    required this.coral,
    required this.onPastel,
    required this.success,
    required this.warning,
    required this.chartSky,
    required this.chartMint,
    required this.chartLavender,
    required this.chartPeach,
    required this.chartPink,
    required this.authoringHeaderBg,
    required this.authoringHeaderFg,
    required this.authoringBackdrop,
    required this.authoringCardBg,
    required this.authoringCardFg,
    required this.authoringCardMutedFg,
    required this.authoringFieldBg,
    required this.authoringCardBorder,
    required this.authoringAccentBg,
    required this.authoringAccentFg,
  });

  // 카테고리 Pill 배경 (파스텔)
  final Color sky;
  final Color mint;
  final Color lavender;
  final Color peach;
  final Color pink;
  final Color lemon;
  final Color coral;

  /// 파스텔 배경 위 텍스트·아이콘 색.
  final Color onPastel;

  /// 루틴 완료 / 정상 동기화.
  final Color success;

  /// 예산 80% 도달, 네트워크 진단 경고 등.
  final Color warning;

  // 차트 시리즈
  final Color chartSky;
  final Color chartMint;
  final Color chartLavender;
  final Color chartPeach;
  final Color chartPink;

  // Authoring card tokens
  final Color authoringHeaderBg;
  final Color authoringHeaderFg;
  final Color authoringBackdrop;
  final Color authoringCardBg;
  final Color authoringCardFg;
  final Color authoringCardMutedFg;
  final Color authoringFieldBg;
  final Color authoringCardBorder;
  final Color authoringAccentBg;
  final Color authoringAccentFg;

  static const TdayColors light = TdayColors(
    sky: Color(0xFFD3EEFC),
    mint: Color(0xFFCFF3E8),
    lavender: Color(0xFFE7E0FB),
    peach: Color(0xFFFFE6C7),
    pink: Color(0xFFFCDDE8),
    lemon: Color(0xFFFBF3C4),
    coral: Color(0xFFFFDCD8),
    onPastel: Color(0xFF1F2A33),
    success: Color(0xFF2E8B57),
    warning: Color(0xFFB26A00),
    chartSky: Color(0xFF5BB8EC),
    chartMint: Color(0xFF7FD1B9),
    chartLavender: Color(0xFFB1A2EC),
    chartPeach: Color(0xFFFFC48A),
    chartPink: Color(0xFFF4A6C1),
    authoringHeaderBg: Color(0xFF0B7FC0),
    authoringHeaderFg: Color(0xFFFFFFFF),
    authoringBackdrop: Color(0xFFD9EFFC),
    authoringCardBg: Color(0xFFFFFFFF),
    authoringCardFg: Color(0xFF111417),
    authoringCardMutedFg: Color(0xFF525B65),
    authoringFieldBg: Color(0xFFF4F6F8),
    authoringCardBorder: Color(0xFFD8E4EE),
    authoringAccentBg: Color(0xFF111417),
    authoringAccentFg: Color(0xFFFFFFFF),
  );

  static const TdayColors dark = TdayColors(
    sky: Color(0xFF1F4A63),
    mint: Color(0xFF1D5045),
    lavender: Color(0xFF3E3570),
    peach: Color(0xFF5A3D12),
    pink: Color(0xFF5C2A3C),
    lemon: Color(0xFF4E4614),
    coral: Color(0xFF5C2420),
    onPastel: Color(0xFFEAF1F7),
    success: Color(0xFF8FD9AE),
    warning: Color(0xFFFFC779),
    chartSky: Color(0xFF5BB8EC),
    chartMint: Color(0xFF7FD1B9),
    chartLavender: Color(0xFFB1A2EC),
    chartPeach: Color(0xFFFFC48A),
    chartPink: Color(0xFFF4A6C1),
    authoringHeaderBg: Color(0xFF0A4F78),
    authoringHeaderFg: Color(0xFFEAF6FF),
    authoringBackdrop: Color(0xFF0B1924),
    authoringCardBg: Color(0xFF14191F),
    authoringCardFg: Color(0xFFF5F8FA),
    authoringCardMutedFg: Color(0xFF9BA5B0),
    authoringFieldBg: Color(0xFF1E252D),
    authoringCardBorder: Color(0xFF2B3642),
    authoringAccentBg: Color(0xFF8CCFF5),
    authoringAccentFg: Color(0xFF00344F),
  );

  /// 카테고리 톤 이름(Figma `Category Chip` variant)으로 파스텔 배경색 조회.
  Color pastel(TdayTone tone) => switch (tone) {
    TdayTone.sky => sky,
    TdayTone.mint => mint,
    TdayTone.lavender => lavender,
    TdayTone.peach => peach,
    TdayTone.pink => pink,
    TdayTone.lemon => lemon,
    TdayTone.coral => coral,
  };

  @override
  TdayColors copyWith({
    Color? sky,
    Color? mint,
    Color? lavender,
    Color? peach,
    Color? pink,
    Color? lemon,
    Color? coral,
    Color? onPastel,
    Color? success,
    Color? warning,
    Color? chartSky,
    Color? chartMint,
    Color? chartLavender,
    Color? chartPeach,
    Color? chartPink,
    Color? authoringHeaderBg,
    Color? authoringHeaderFg,
    Color? authoringBackdrop,
    Color? authoringCardBg,
    Color? authoringCardFg,
    Color? authoringCardMutedFg,
    Color? authoringFieldBg,
    Color? authoringCardBorder,
    Color? authoringAccentBg,
    Color? authoringAccentFg,
  }) {
    return TdayColors(
      sky: sky ?? this.sky,
      mint: mint ?? this.mint,
      lavender: lavender ?? this.lavender,
      peach: peach ?? this.peach,
      pink: pink ?? this.pink,
      lemon: lemon ?? this.lemon,
      coral: coral ?? this.coral,
      onPastel: onPastel ?? this.onPastel,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      chartSky: chartSky ?? this.chartSky,
      chartMint: chartMint ?? this.chartMint,
      chartLavender: chartLavender ?? this.chartLavender,
      chartPeach: chartPeach ?? this.chartPeach,
      chartPink: chartPink ?? this.chartPink,
      authoringHeaderBg: authoringHeaderBg ?? this.authoringHeaderBg,
      authoringHeaderFg: authoringHeaderFg ?? this.authoringHeaderFg,
      authoringBackdrop: authoringBackdrop ?? this.authoringBackdrop,
      authoringCardBg: authoringCardBg ?? this.authoringCardBg,
      authoringCardFg: authoringCardFg ?? this.authoringCardFg,
      authoringCardMutedFg: authoringCardMutedFg ?? this.authoringCardMutedFg,
      authoringFieldBg: authoringFieldBg ?? this.authoringFieldBg,
      authoringCardBorder: authoringCardBorder ?? this.authoringCardBorder,
      authoringAccentBg: authoringAccentBg ?? this.authoringAccentBg,
      authoringAccentFg: authoringAccentFg ?? this.authoringAccentFg,
    );
  }

  @override
  TdayColors lerp(ThemeExtension<TdayColors>? other, double t) {
    if (other is! TdayColors) return this;
    return TdayColors(
      sky: Color.lerp(sky, other.sky, t)!,
      mint: Color.lerp(mint, other.mint, t)!,
      lavender: Color.lerp(lavender, other.lavender, t)!,
      peach: Color.lerp(peach, other.peach, t)!,
      pink: Color.lerp(pink, other.pink, t)!,
      lemon: Color.lerp(lemon, other.lemon, t)!,
      coral: Color.lerp(coral, other.coral, t)!,
      onPastel: Color.lerp(onPastel, other.onPastel, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      chartSky: Color.lerp(chartSky, other.chartSky, t)!,
      chartMint: Color.lerp(chartMint, other.chartMint, t)!,
      chartLavender: Color.lerp(chartLavender, other.chartLavender, t)!,
      chartPeach: Color.lerp(chartPeach, other.chartPeach, t)!,
      chartPink: Color.lerp(chartPink, other.chartPink, t)!,
      authoringHeaderBg: Color.lerp(
        authoringHeaderBg,
        other.authoringHeaderBg,
        t,
      )!,
      authoringHeaderFg: Color.lerp(
        authoringHeaderFg,
        other.authoringHeaderFg,
        t,
      )!,
      authoringBackdrop: Color.lerp(
        authoringBackdrop,
        other.authoringBackdrop,
        t,
      )!,
      authoringCardBg: Color.lerp(authoringCardBg, other.authoringCardBg, t)!,
      authoringCardFg: Color.lerp(authoringCardFg, other.authoringCardFg, t)!,
      authoringCardMutedFg: Color.lerp(
        authoringCardMutedFg,
        other.authoringCardMutedFg,
        t,
      )!,
      authoringFieldBg: Color.lerp(
        authoringFieldBg,
        other.authoringFieldBg,
        t,
      )!,
      authoringCardBorder: Color.lerp(
        authoringCardBorder,
        other.authoringCardBorder,
        t,
      )!,
      authoringAccentBg: Color.lerp(
        authoringAccentBg,
        other.authoringAccentBg,
        t,
      )!,
      authoringAccentFg: Color.lerp(
        authoringAccentFg,
        other.authoringAccentFg,
        t,
      )!,
    );
  }
}

/// Figma `Category Chip`의 tone variant.
enum TdayTone { sky, mint, lavender, peach, pink, lemon, coral }
