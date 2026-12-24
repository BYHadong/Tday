import 'package:material_ui/material_ui.dart';

import '../../theme/tday_theme.dart' hide TdayTone;
import '../domain/domain.dart';
import 'tday_category_icon.dart';

/// Pastel category pill mapped to [TdayColors].
class TdayCategoryChip extends StatelessWidget {
  const TdayCategoryChip({
    super.key,
    required this.category,
    this.selected = false,
    this.onTap,
  });

  final Category category;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final cs = Theme.of(context).colorScheme;
    final bg = selected ? cs.primaryContainer : _toneColor(tday, category.tone);
    final fg = selected ? cs.onPrimaryContainer : tday.onPastel;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(TdayRadius.md),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: TdaySpace.s8,
          vertical: TdaySpace.s4,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(TdayRadius.md),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TdayCategoryIcon(
              iconName: category.iconName,
              categoryName: category.name,
              size: 14,
              color: fg,
              accentColor: fg.withValues(alpha: 0.18),
            ),
            const SizedBox(width: TdaySpace.s4),
            Text(
              category.name,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: fg),
            ),
          ],
        ),
      ),
    );
  }

  Color _toneColor(TdayColors c, TdayTone tone) => switch (tone) {
    TdayTone.sky => c.sky,
    TdayTone.mint => c.mint,
    TdayTone.lavender => c.lavender,
    TdayTone.peach => c.peach,
    TdayTone.pink => c.pink,
    TdayTone.lemon => c.lemon,
    TdayTone.coral => c.coral,
  };
}

/// Compact badge indicating AI-generated draft vs user-edited record.
class TdayAiBadge extends StatelessWidget {
  const TdayAiBadge({super.key, required this.sourceVersion});

  final SourceVersion sourceVersion;

  @override
  Widget build(BuildContext context) {
    if (sourceVersion != SourceVersion.aiDraft) {
      return const SizedBox.shrink();
    }
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s8,
        vertical: TdaySpace.s4,
      ),
      decoration: BoxDecoration(
        color: cs.tertiaryContainer,
        borderRadius: BorderRadius.circular(TdayRadius.xs),
      ),
      child: Text(
        'AI 초안',
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: cs.onTertiaryContainer),
      ),
    );
  }
}

/// Formats PC/Mobile LAN connection status consistently across Home and Shell.
String formatPcSyncStatusLabel({
  required bool isConnected,
  int pendingCount = 0,
  bool isDesktopHub = false,
}) {
  final base = isDesktopHub
      ? (isConnected ? '모바일 연결' : '모바일 미연결')
      : (isConnected ? 'PC 연결' : 'PC미연결');
  return pendingCount > 0 ? '$base · 대기 $pendingCount건' : base;
}

/// Status pill showing local-only / LAN sync state.
class TdaySyncStatusPill extends StatelessWidget {
  const TdaySyncStatusPill({super.key, required this.isConnected, this.label});

  final bool isConnected;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final cs = Theme.of(context).colorScheme;
    final dotColor = isConnected ? tday.success : cs.outline;
    final text = label ?? formatPcSyncStatusLabel(isConnected: isConnected);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s12,
        vertical: TdaySpace.s8,
      ),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(TdayRadius.sm),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: TdaySpace.s8,
            height: TdaySpace.s8,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: TdaySpace.s8),
          Flexible(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
