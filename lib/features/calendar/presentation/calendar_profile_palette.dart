import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';

/// Resolved light/dark-mode-safe colors for a Google Calendar profile.
class CalendarProfileColorStyle {
  const CalendarProfileColorStyle({
    required this.calendarId,
    required this.label,
    required this.accent,
    required this.pillBg,
    required this.pillFg,
    this.isPrimary = false,
  });

  final String calendarId;
  final String label;
  final Color accent;
  final Color pillBg;
  final Color pillFg;
  final bool isPrimary;
}

/// Assigns distinct, high-contrast colors to each Google Calendar profile.
class CalendarProfilePalette {
  CalendarProfilePalette._();

  static const List<Color> _palette = [
    Color(0xFF0B7FC0), // Ocean Blue
    Color(0xFF1E8E5A), // Emerald Green
    Color(0xFF7C3AED), // Royal Violet
    Color(0xFFE11D48), // Rose Crimson
    Color(0xFFD97706), // Amber Gold
    Color(0xFF0D9488), // Teal
    Color(0xFF2563EB), // Indigo Blue
    Color(0xFFC026D3), // Fuchsia
    Color(0xFFEA580C), // Tangerine
    Color(0xFF4F46E5), // Deep Iris
  ];

  static Map<String, CalendarProfileColorStyle> resolveAll({
    required List<GoogleCalendarInfo> calendars,
    required Brightness brightness,
    Iterable<String> extraCalendarIds = const [],
  }) {
    final ordered = List<GoogleCalendarInfo>.from(calendars)
      ..sort((a, b) {
        if (a.primary != b.primary) return a.primary ? -1 : 1;
        return a.id.compareTo(b.id);
      });

    final knownIds = ordered.map((c) => c.id).toSet();
    final hasPrimary = ordered.any((c) => c.primary);

    final sortedExtras = extraCalendarIds.toSet().toList()..sort();
    for (final extraId in sortedExtras) {
      if (knownIds.contains(extraId)) continue;
      if (extraId == 'primary' && hasPrimary) continue;
      ordered.add(
        GoogleCalendarInfo(
          id: extraId,
          summary: _fallbackSummary(extraId),
          primary: extraId == 'primary',
        ),
      );
      knownIds.add(extraId);
    }

    final result = <String, CalendarProfileColorStyle>{};
    final usedHueBuckets = <int>{};
    var paletteIndex = 0;

    for (final cal in ordered) {
      final parsed = _parseHexColor(cal.backgroundColor);
      Color chosen;
      if (parsed != null) {
        final bucket = _hueBucket(parsed);
        if (!usedHueBuckets.contains(bucket)) {
          chosen = parsed;
          usedHueBuckets.add(bucket);
        } else {
          chosen = _nextUnusedPaletteColor(usedHueBuckets, paletteIndex);
          paletteIndex++;
        }
      } else {
        chosen = _nextUnusedPaletteColor(usedHueBuckets, paletteIndex);
        paletteIndex++;
      }

      final style = _buildStyle(
        calendarId: cal.id,
        label: cal.summary,
        seed: chosen,
        brightness: brightness,
        isPrimary: cal.primary,
      );
      result[cal.id] = style;
      if (cal.primary && !result.containsKey('primary')) {
        result['primary'] = style;
      }
    }

    return result;
  }

  static Color _nextUnusedPaletteColor(Set<int> usedHueBuckets, int startIdx) {
    for (var offset = 0; offset < _palette.length; offset++) {
      final candidate = _palette[(startIdx + offset) % _palette.length];
      final bucket = _hueBucket(candidate);
      if (!usedHueBuckets.contains(bucket)) {
        usedHueBuckets.add(bucket);
        return candidate;
      }
    }
    return _palette[startIdx % _palette.length];
  }

  static int _hueBucket(Color color) {
    final hsl = HSLColor.fromColor(color);
    return (hsl.hue / 24).round() % 15;
  }

  static CalendarProfileColorStyle _buildStyle({
    required String calendarId,
    required String label,
    required Color seed,
    required Brightness brightness,
    required bool isPrimary,
  }) {
    final base = HSLColor.fromColor(seed);
    final hsl = base.withSaturation(base.saturation.clamp(0.55, 0.85));
    if (brightness == Brightness.dark) {
      return CalendarProfileColorStyle(
        calendarId: calendarId,
        label: label,
        accent: hsl.withLightness(hsl.lightness.clamp(0.58, 0.72)).toColor(),
        pillBg: hsl
            .withSaturation((hsl.saturation * 0.65).clamp(0.30, 0.70))
            .withLightness(0.22)
            .toColor(),
        pillFg: hsl
            .withSaturation((hsl.saturation * 0.75).clamp(0.35, 0.80))
            .withLightness(0.86)
            .toColor(),
        isPrimary: isPrimary,
      );
    }
    return CalendarProfileColorStyle(
      calendarId: calendarId,
      label: label,
      accent: hsl.withLightness(hsl.lightness.clamp(0.36, 0.48)).toColor(),
      pillBg: hsl
          .withSaturation((hsl.saturation * 0.75).clamp(0.35, 0.75))
          .withLightness(0.93)
          .toColor(),
      pillFg: hsl
          .withSaturation((hsl.saturation * 0.90).clamp(0.45, 0.88))
          .withLightness(0.24)
          .toColor(),
      isPrimary: isPrimary,
    );
  }

  static Color? _parseHexColor(String? hex) {
    if (hex == null || !hex.startsWith('#')) return null;
    final clean = hex.substring(1);
    if (clean.length != 6) return null;
    final value = int.tryParse('FF$clean', radix: 16);
    return value == null ? null : Color(value);
  }

  static String _fallbackSummary(String id) {
    if (id == 'primary') return '기본 캘린더';
    if (id.contains('@')) return id;
    return id.length > 18 ? '${id.substring(0, 18)}…' : id;
  }
}
