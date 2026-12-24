import 'package:material_ui/material_ui.dart';

import '../../theme/tday_theme.dart';

/// Shared top title tabs (`가계부   통계`) used by both Ledger and Stats screens.
class LedgerStatsTitleTabs extends StatelessWidget {
  const LedgerStatsTitleTabs({
    super.key,
    required this.isLedgerSelected,
    required this.onSelectLedger,
    required this.onSelectStats,
    this.trailing,
  });

  final bool isLedgerSelected;
  final VoidCallback onSelectLedger;
  final VoidCallback onSelectStats;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final inactiveColor = cs.onSurface.withValues(alpha: 0.36);

    Widget buildTab({
      required String label,
      required bool selected,
      required VoidCallback onTap,
    }) {
      return Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(TdayRadius.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: TdaySpace.s8,
                vertical: 6,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: 1,
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: tt.headlineSmall?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected ? cs.onSurface : inactiveColor,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        buildTab(
          label: '가계부',
          selected: isLedgerSelected,
          onTap: onSelectLedger,
        ),
        const SizedBox(width: TdaySpace.s4),
        buildTab(
          label: '통계',
          selected: !isLedgerSelected,
          onTap: onSelectStats,
        ),
        if (trailing != null) ...[const Spacer(), Flexible(child: trailing!)],
      ],
    );
  }
}
