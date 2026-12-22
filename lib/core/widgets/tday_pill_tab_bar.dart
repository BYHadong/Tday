import 'package:material_ui/material_ui.dart';

import '../../theme/tday_theme.dart';

/// Descriptor for a single segment in [TdayPillTabBar].
class TdayPillTabItem<T> {
  const TdayPillTabItem({required this.value, required this.label, this.key});

  final T value;
  final String label;
  final Key? key;
}

/// Unified floating pill tab bar with a Sky-to-Lavender gradient active pill
/// border, matching Image 6 (`media_1797946587851_b3d8a9d4.png`).
class TdayPillTabBar<T> extends StatelessWidget {
  const TdayPillTabBar({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
    this.expand = true,
    this.compact = false,
  });

  final List<TdayPillTabItem<T>> items;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool expand;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final duration = disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 180);
    final itemHeight = compact ? 32.0 : 36.0;
    final selectedIndex = items.indexWhere((item) => item.value == selected);

    Widget buildActivePill({Widget? child}) {
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(TdayRadius.full),
          gradient: LinearGradient(
            colors: [tday.tabActiveBorderStart, tday.tabActiveBorderEnd],
          ),
          boxShadow: [
            BoxShadow(
              color: tday.tabActiveGlow,
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(1.5),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: tday.tabActiveBg,
              borderRadius: BorderRadius.circular(TdayRadius.full),
            ),
            child: child,
          ),
        ),
      );
    }

    Widget buildLabel(TdayPillTabItem<T> item, bool isSelected) {
      return Center(
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? TdaySpace.s8 : TdaySpace.s12,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              item.label,
              maxLines: 1,
              softWrap: false,
              style: (compact ? tt.labelMedium : tt.labelLarge)?.copyWith(
                color: isSelected ? cs.onSurface : cs.onSurfaceVariant,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tday.tabTrackBg,
        borderRadius: BorderRadius.circular(TdayRadius.full),
        border: Border.all(color: tday.tabTrackBorder),
      ),
      child: expand
          ? LayoutBuilder(
              builder: (context, constraints) {
                final count = items.isEmpty ? 1 : items.length;
                final hasFiniteWidth = constraints.maxWidth.isFinite;
                final itemWidth = hasFiniteWidth
                    ? constraints.maxWidth / count
                    : 88.0;
                final activeLeft =
                    (selectedIndex < 0 ? 0 : selectedIndex) * itemWidth;

                return SizedBox(
                  height: itemHeight,
                  width: hasFiniteWidth ? constraints.maxWidth : null,
                  child: Stack(
                    children: [
                      if (selectedIndex >= 0)
                        AnimatedPositioned(
                          duration: duration,
                          curve: Curves.easeOutCubic,
                          left: activeLeft,
                          top: 0,
                          bottom: 0,
                          width: itemWidth,
                          child: buildActivePill(),
                        ),
                      Row(
                        children: [
                          for (final item in items)
                            Expanded(
                              child: GestureDetector(
                                key: item.key,
                                behavior: HitTestBehavior.opaque,
                                onTap: () => onChanged(item.value),
                                child: Semantics(
                                  button: true,
                                  selected: item.value == selected,
                                  label: item.label,
                                  child: SizedBox(
                                    height: itemHeight,
                                    child: buildLabel(
                                      item,
                                      item.value == selected,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final item in items)
                  GestureDetector(
                    key: item.key,
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(item.value),
                    child: Semantics(
                      button: true,
                      selected: item.value == selected,
                      label: item.label,
                      child: SizedBox(
                        height: itemHeight,
                        child: item.value == selected
                            ? buildActivePill(child: buildLabel(item, true))
                            : buildLabel(item, false),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
