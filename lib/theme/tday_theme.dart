import 'package:material_ui/material_ui.dart';

import 'tday_colors.dart';
import 'tday_tokens.dart';

export 'tday_colors.dart';
export 'tday_tokens.dart';

/// Figma `Tday` 디자인(Material 3, Primary Sky + Pastel)을 그대로 옮긴 앱 테마.
///
/// - 선택 상태(NavigationBar / Drawer / Rail 인디케이터, SegmentedButton,
///   FilterChip)는 M3 기본값 secondaryContainer 대신 하늘색 primaryContainer.
/// - Card: Outlined 스타일(surfaceContainerLowest + outlineVariant, radius 16).
/// - Dialog·BottomSheet radius 28, Chip 8, FAB 16.
abstract final class TdayTheme {
  static final ThemeData light = _build(
    TdayColorSchemes.light,
    TdayColors.light,
  );
  static final ThemeData dark = _build(TdayColorSchemes.dark, TdayColors.dark);

  static ThemeData _build(ColorScheme cs, TdayColors ext) {
    final text = TdayTypography.textTheme.apply(
      bodyColor: cs.onSurface,
      displayColor: cs.onSurface,
    );

    WidgetStateProperty<T> selected<T>(T on, T off) =>
        WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? on : off,
        );

    return ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      brightness: cs.brightness,
      fontFamily: TdayTypography.fontFamily,
      textTheme: text,
      scaffoldBackgroundColor: cs.surface,
      extensions: [ext],

      appBarTheme: AppBarThemeData(
        backgroundColor: cs.surface,
        foregroundColor: cs.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge,
      ),

      cardTheme: CardThemeData(
        color: cs.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TdayRadius.lg),
          side: BorderSide(color: cs.outlineVariant),
        ),
      ),

      // Mobile 하단 5탭 (Figma: Nav/Bar Item)
      navigationBarTheme: NavigationBarThemeData(
        height: 74,
        backgroundColor: cs.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: cs.primaryContainer,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TdayRadius.md),
          side: BorderSide(color: cs.primary.withValues(alpha: 0.35)),
        ),
        labelTextStyle: selected(
          text.labelMedium!.copyWith(color: cs.onSurface),
          text.labelMedium!.copyWith(color: cs.onSurfaceVariant),
        ),
        iconTheme: selected(
          IconThemeData(color: cs.onPrimaryContainer, size: 24),
          IconThemeData(color: cs.onSurfaceVariant, size: 24),
        ),
      ),

      // PC 좌측 240px 사이드바 (Figma: Nav/Drawer Item)
      navigationDrawerTheme: NavigationDrawerThemeData(
        backgroundColor: cs.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        tileHeight: 48,
        indicatorColor: cs.primaryContainer,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TdayRadius.md),
          side: BorderSide(color: cs.primary.withValues(alpha: 0.35)),
        ),
        labelTextStyle: selected(
          text.labelLarge!.copyWith(color: cs.onPrimaryContainer),
          text.labelLarge!.copyWith(color: cs.onSurfaceVariant),
        ),
        iconTheme: selected(
          IconThemeData(color: cs.onPrimaryContainer),
          IconThemeData(color: cs.onSurfaceVariant),
        ),
      ),

      // Tablet 72px NavigationRail
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: cs.surfaceContainerLow,
        indicatorColor: cs.primaryContainer,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TdayRadius.md),
          side: BorderSide(color: cs.primary.withValues(alpha: 0.35)),
        ),
        selectedIconTheme: IconThemeData(color: cs.onPrimaryContainer),
        unselectedIconTheme: IconThemeData(color: cs.onSurfaceVariant),
        selectedLabelTextStyle: text.labelMedium!.copyWith(color: cs.onSurface),
        unselectedLabelTextStyle: text.labelMedium!.copyWith(
          color: cs.onSurfaceVariant,
        ),
      ),

      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: selected(
            cs.primaryContainer,
            cs.surfaceContainerLow,
          ),
          foregroundColor: selected(cs.onPrimaryContainer, cs.onSurface),
          iconColor: selected(cs.onPrimaryContainer, cs.onSurface),
          side: WidgetStatePropertyAll(BorderSide(color: cs.outlineVariant)),
          shape: const WidgetStatePropertyAll(StadiumBorder()),
          textStyle: selected(
            text.labelLarge!.copyWith(fontWeight: FontWeight.w700),
            text.labelLarge!,
          ),
        ),
      ),

      // FilterChip / 카테고리 Pill (Figma: radius 8, 선택 시 primaryContainer)
      chipTheme: ChipThemeData(
        backgroundColor: Colors.transparent,
        selectedColor: cs.primaryContainer,
        checkmarkColor: cs.onPrimaryContainer,
        labelStyle: text.labelLarge!.copyWith(color: cs.onSurfaceVariant),
        secondaryLabelStyle: text.labelLarge!.copyWith(
          color: cs.onPrimaryContainer,
        ),
        side: BorderSide(color: cs.outlineVariant),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TdayRadius.md),
        ),
        iconTheme: IconThemeData(color: cs.primary, size: 18),
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 40),
          textStyle: text.labelLarge,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(TdayRadius.md),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 40),
          textStyle: text.labelLarge,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(TdayRadius.md),
          ),
          side: BorderSide(color: cs.outline),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 40),
          textStyle: text.labelLarge,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(TdayRadius.md),
          ),
        ),
      ),

      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TdayRadius.xs),
        ),
      ),

      // 3초 퀵 캡처 FAB (Figma: primaryContainer, radius 16)
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: cs.primaryContainer,
        foregroundColor: cs.onPrimaryContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TdayRadius.lg),
        ),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cs.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: cs.outline,
        dragHandleSize: const Size(32, 4),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(TdayRadius.xl),
          ),
        ),
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: cs.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TdayRadius.xl),
        ),
        titleTextStyle: text.headlineSmall,
        contentTextStyle: text.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
      ),

      inputDecorationTheme: InputDecorationThemeData(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(TdayRadius.md),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(TdayRadius.md),
          borderSide: BorderSide(color: cs.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(TdayRadius.md),
          borderSide: BorderSide(color: cs.primary, width: 2),
        ),
      ),

      searchBarTheme: SearchBarThemeData(
        backgroundColor: WidgetStatePropertyAll(cs.surfaceContainerHigh),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(0),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
        hintStyle: WidgetStatePropertyAll(
          text.bodyLarge!.copyWith(color: cs.onSurfaceVariant),
        ),
      ),

      dividerTheme: DividerThemeData(
        color: cs.outlineVariant,
        thickness: 1,
        space: 1,
      ),

      listTileTheme: ListTileThemeData(
        iconColor: cs.onSurfaceVariant,
        titleTextStyle: text.bodyLarge,
        subtitleTextStyle: text.bodySmall!.copyWith(color: cs.onSurfaceVariant),
      ),

      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: cs.primary,
        linearTrackColor: cs.surfaceContainerHighest,
        circularTrackColor: cs.surfaceContainerHighest,
      ),

      // PC 가계부 데이터 테이블
      dataTableTheme: DataTableThemeData(
        headingRowColor: WidgetStatePropertyAll(cs.surfaceContainer),
        headingTextStyle: text.labelLarge!.copyWith(color: cs.onSurfaceVariant),
        dataTextStyle: text.bodyMedium,
        dataRowMinHeight: 56,
        dataRowMaxHeight: 56,
        dividerThickness: 1,
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TdayRadius.md),
        ),
      ),
    );
  }
}

extension TdayThemeContext on BuildContext {
  /// 파스텔/시맨틱/차트 확장 색.
  TdayColors get tdayColors => Theme.of(this).extension<TdayColors>()!;
}
