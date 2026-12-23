import 'dart:math' as math;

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
/// border, smooth sliding indicator, and horizontal scroll on narrow widths.
class TdayPillTabBar<T> extends StatefulWidget {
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
  State<TdayPillTabBar<T>> createState() => _TdayPillTabBarState<T>();
}

class _TdayPillTabBarState<T> extends State<TdayPillTabBar<T>> {
  final List<GlobalKey> _itemKeys = [];

  @override
  void initState() {
    super.initState();
    _syncKeys();
  }

  @override
  void didUpdateWidget(covariant TdayPillTabBar<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length) {
      _syncKeys();
    }
    if (oldWidget.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollSelectedIntoView(),
      );
    }
  }

  void _syncKeys() {
    while (_itemKeys.length < widget.items.length) {
      _itemKeys.add(GlobalKey());
    }
    if (_itemKeys.length > widget.items.length) {
      _itemKeys.removeRange(widget.items.length, _itemKeys.length);
    }
  }

  void _scrollSelectedIntoView() {
    if (!mounted) return;
    final idx = widget.items.indexWhere((i) => i.value == widget.selected);
    if (idx < 0 || idx >= _itemKeys.length) return;
    final ctx = _itemKeys[idx].currentContext;
    if (ctx == null) return;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.5,
      duration: disableAnimations
          ? Duration.zero
          : const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  double _minSlotWidth(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final maxChars = widget.items.fold<int>(
      2,
      (m, item) => math.max(m, item.label.length),
    );
    final base = widget.compact ? 30.0 : 44.0;
    final perChar = widget.compact ? 8.5 : 10.0;
    return ((base + maxChars * perChar) * textScale).clamp(
      widget.compact ? 44.0 : 56.0,
      116.0,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final duration = disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 240);
    final itemHeight = widget.compact ? 32.0 : 36.0;
    final selectedIndex = widget.items.indexWhere(
      (item) => item.value == widget.selected,
    );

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

    Widget buildLabel(
      TdayPillTabItem<T> item,
      bool isSelected,
      double itemWidth,
    ) {
      final hPad = itemWidth < 108
          ? 6.0
          : (widget.compact ? TdaySpace.s8 : TdaySpace.s12);
      return Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: hPad),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              item.label,
              maxLines: 1,
              softWrap: false,
              style: (widget.compact ? tt.labelMedium : tt.labelLarge)
                  ?.copyWith(
                    color: isSelected ? cs.onSurface : cs.onSurfaceVariant,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  ),
            ),
          ),
        ),
      );
    }

    Widget buildTrackContent(double totalWidth, double itemWidth) {
      final activeLeft = (selectedIndex < 0 ? 0 : selectedIndex) * itemWidth;
      return SizedBox(
        height: itemHeight,
        width: totalWidth,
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
                for (var idx = 0; idx < widget.items.length; idx++)
                  SizedBox(
                    key: _itemKeys[idx],
                    width: itemWidth,
                    height: itemHeight,
                    child: GestureDetector(
                      key: widget.items[idx].key,
                      behavior: HitTestBehavior.opaque,
                      onTap: () => widget.onChanged(widget.items[idx].value),
                      child: Semantics(
                        button: true,
                        selected: widget.items[idx].value == widget.selected,
                        label: widget.items[idx].label,
                        child: buildLabel(
                          widget.items[idx],
                          widget.items[idx].value == widget.selected,
                          itemWidth,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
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
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = widget.items.isEmpty ? 1 : widget.items.length;
          final hasFiniteWidth = constraints.maxWidth.isFinite;
          final minSlotW = _minSlotWidth(context);
          final minTotalW = minSlotW * count;
          final needsScroll =
              !widget.expand ||
              !hasFiniteWidth ||
              (count >= 5 && constraints.maxWidth < minTotalW);

          if (!needsScroll) {
            final itemWidth = constraints.maxWidth / count;
            final track = buildTrackContent(constraints.maxWidth, itemWidth);
            if (count <= 1) return track;
            return GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragEnd: (details) {
                final vx = details.primaryVelocity ?? 0;
                if (vx.abs() < 180 || selectedIndex < 0) return;
                final nextIdx = vx < 0 ? selectedIndex + 1 : selectedIndex - 1;
                if (nextIdx >= 0 && nextIdx < count) {
                  widget.onChanged(widget.items[nextIdx].value);
                }
              },
              child: track,
            );
          }

          final scrollItemWidth = minSlotW;
          final totalWidth = scrollItemWidth * count;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: buildTrackContent(totalWidth, scrollItemWidth),
          );
        },
      ),
    );
  }
}
