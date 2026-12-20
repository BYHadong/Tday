import 'package:material_ui/material_ui.dart';

import '../../theme/tday_theme.dart';
import '../domain/domain.dart';
import 'tday_category_icon.dart';

/// Shows an authoring modal as a centered Dialog on tablet/desktop (`>= 600`)
/// or a ModalBottomSheet on mobile (`< 600`), with transparent background.
Future<T?> showTdayAuthoringModal<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final width = MediaQuery.sizeOf(context).width;
  if (width >= 600) {
    return showDialog<T>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(TdaySpace.s24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 760),
          child: builder(ctx),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(
        top: TdaySpace.s32,
        bottom: MediaQuery.viewInsetsOf(ctx).bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.9,
        ),
        child: builder(ctx),
      ),
    ),
  );
}

/// Unified card-based authoring shell with header banner, scrollable backdrop,
/// stacked section cards, and pinned footer.
class TdayAuthoringShell extends StatelessWidget {
  const TdayAuthoringShell({
    super.key,
    required this.heroIcon,
    required this.title,
    this.subtitle,
    this.headerTrailing,
    required this.children,
    this.leadingFooterAction,
    this.cancelLabel = '취소',
    this.submitLabel = '저장',
    this.onCancel,
    required this.onSubmit,
  });

  final IconData heroIcon;
  final String title;
  final String? subtitle;
  final Widget? headerTrailing;
  final List<Widget> children;
  final Widget? leadingFooterAction;
  final String cancelLabel;
  final String submitLabel;
  final VoidCallback? onCancel;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final tt = Theme.of(context).textTheme;

    return ClipRRect(
      borderRadius: BorderRadius.circular(TdayRadius.xl),
      child: Material(
        color: tday.authoringBackdrop,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: tday.authoringHeaderBg,
              padding: const EdgeInsets.symmetric(
                horizontal: TdaySpace.s16,
                vertical: TdaySpace.s16,
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: tday.authoringHeaderFg.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(TdayRadius.md),
                    ),
                    child: Icon(heroIcon, color: tday.authoringHeaderFg),
                  ),
                  const SizedBox(width: TdaySpace.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: tt.titleMedium?.copyWith(
                            color: tday.authoringHeaderFg,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: TdaySpace.s4),
                          Text(
                            subtitle!,
                            style: tt.bodySmall?.copyWith(
                              color: tday.authoringHeaderFg.withValues(
                                alpha: 0.85,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  ?headerTrailing,
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(TdaySpace.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < children.length; i++) ...[
                      if (i > 0) const SizedBox(height: TdaySpace.s12),
                      children[i],
                    ],
                  ],
                ),
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: tday.authoringCardBg,
                border: Border(
                  top: BorderSide(color: tday.authoringCardBorder),
                ),
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: TdaySpace.s16,
                vertical: TdaySpace.s12,
              ),
              child: Row(
                children: [
                  if (leadingFooterAction != null) ...[
                    leadingFooterAction!,
                    const SizedBox(width: TdaySpace.s8),
                  ],
                  const Spacer(),
                  TextButton(
                    onPressed: onCancel ?? () => Navigator.of(context).pop(),
                    child: Text(cancelLabel),
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: tday.authoringAccentBg,
                      foregroundColor: tday.authoringAccentFg,
                    ),
                    onPressed: onSubmit,
                    child: Text(submitLabel),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Crisp section card inside [TdayAuthoringShell].
class TdayAuthoringSectionCard extends StatelessWidget {
  const TdayAuthoringSectionCard({
    super.key,
    required this.icon,
    required this.title,
    this.badgeText,
    this.trailing,
    required this.child,
  });

  final IconData icon;
  final String title;
  final String? badgeText;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final tt = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(TdaySpace.s16),
      decoration: BoxDecoration(
        color: tday.authoringCardBg,
        borderRadius: BorderRadius.circular(TdayRadius.lg),
        border: Border.all(color: tday.authoringCardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: tday.authoringFieldBg,
                  borderRadius: BorderRadius.circular(TdayRadius.sm),
                ),
                child: Icon(icon, size: 16, color: tday.authoringCardFg),
              ),
              const SizedBox(width: TdaySpace.s8),
              Text(
                title,
                style: tt.titleSmall?.copyWith(
                  color: tday.authoringCardFg,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (badgeText != null) ...[
                const SizedBox(width: TdaySpace.s8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s8,
                    vertical: TdaySpace.s4,
                  ),
                  decoration: BoxDecoration(
                    color: tday.authoringFieldBg,
                    borderRadius: BorderRadius.circular(TdayRadius.full),
                  ),
                  child: Text(
                    badgeText!,
                    style: tt.labelSmall?.copyWith(
                      color: tday.authoringCardMutedFg,
                    ),
                  ),
                ),
              ],
              const Spacer(),
              ?trailing,
            ],
          ),
          const SizedBox(height: TdaySpace.s12),
          child,
        ],
      ),
    );
  }
}

/// Option item for [TdayAuthoringIconTileRow].
class TdayAuthoringIconTileOption<T> {
  const TdayAuthoringIconTileOption({
    required this.value,
    required this.label,
    this.icon,
    this.emoji,
  });

  final T value;
  final String label;
  final IconData? icon;
  final String? emoji;
}

/// Visual icon+label selector cards.
class TdayAuthoringIconTileRow<T> extends StatelessWidget {
  const TdayAuthoringIconTileRow({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final List<TdayAuthoringIconTileOption<T>> options;
  final T? selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final tt = Theme.of(context).textTheme;

    return Row(
      children: [
        for (var i = 0; i < options.length; i++) ...[
          if (i > 0) const SizedBox(width: TdaySpace.s8),
          Expanded(
            child: _IconTileItem(
              option: options[i],
              isSelected: options[i].value == selected,
              tday: tday,
              tt: tt,
              onTap: () => onSelected(options[i].value),
            ),
          ),
        ],
      ],
    );
  }
}

class _IconTileItem<T> extends StatelessWidget {
  const _IconTileItem({
    required this.option,
    required this.isSelected,
    required this.tday,
    required this.tt,
    required this.onTap,
  });

  final TdayAuthoringIconTileOption<T> option;
  final bool isSelected;
  final TdayColors tday;
  final TextTheme tt;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = isSelected ? tday.authoringAccentBg : tday.authoringFieldBg;
    final fg = isSelected ? tday.authoringAccentFg : tday.authoringCardFg;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(TdayRadius.md),
      child: Container(
        padding: const EdgeInsets.symmetric(
          vertical: TdaySpace.s8,
          horizontal: TdaySpace.s8,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(TdayRadius.md),
          border: Border.all(
            color: isSelected
                ? tday.authoringAccentBg
                : tday.authoringCardBorder,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (option.emoji != null)
              Text(option.emoji!, style: const TextStyle(fontSize: 18))
            else if (option.icon != null)
              Icon(option.icon, size: 18, color: fg),
            const SizedBox(height: TdaySpace.s4),
            Text(
              option.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tt.labelMedium?.copyWith(
                color: fg,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Visual grid/row of [TdayCategoryBadgeAvatar] + name cards.
class TdayAuthoringCategoryPicker extends StatelessWidget {
  const TdayAuthoringCategoryPicker({
    super.key,
    required this.categories,
    required this.selectedId,
    required this.onSelected,
  });

  final List<Category> categories;
  final String? selectedId;
  final ValueChanged<Category> onSelected;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final tt = Theme.of(context).textTheme;

    return Wrap(
      spacing: TdaySpace.s8,
      runSpacing: TdaySpace.s8,
      children: [
        for (final cat in categories)
          InkWell(
            onTap: () => onSelected(cat),
            borderRadius: BorderRadius.circular(TdayRadius.md),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: TdaySpace.s12,
                vertical: TdaySpace.s8,
              ),
              decoration: BoxDecoration(
                color: cat.id == selectedId
                    ? tday.authoringAccentBg
                    : tday.authoringFieldBg,
                borderRadius: BorderRadius.circular(TdayRadius.md),
                border: Border.all(
                  color: cat.id == selectedId
                      ? tday.authoringAccentBg
                      : tday.authoringCardBorder,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TdayCategoryBadgeAvatar(
                    tone: cat.tone,
                    iconName: cat.iconName,
                    categoryName: cat.name,
                    size: 26,
                  ),
                  const SizedBox(width: TdaySpace.s8),
                  Text(
                    cat.name,
                    style: tt.labelMedium?.copyWith(
                      color: cat.id == selectedId
                          ? tday.authoringAccentFg
                          : tday.authoringCardFg,
                      fontWeight: cat.id == selectedId
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Clean rounded-12 input decoration using [TdayColors.authoringFieldBg].
abstract final class TdayAuthoringInputDecoration {
  static InputDecoration of(
    BuildContext context, {
    String? hintText,
    IconData? prefixIcon,
    String? suffixText,
  }) {
    final tday = context.tdayColors;
    return InputDecoration(
      hintText: hintText,
      suffixText: suffixText,
      prefixIcon: prefixIcon != null
          ? Icon(prefixIcon, size: 18, color: tday.authoringCardMutedFg)
          : null,
      filled: true,
      fillColor: tday.authoringFieldBg,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s12,
        vertical: TdaySpace.s12,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(TdayRadius.md),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(TdayRadius.md),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(TdayRadius.md),
        borderSide: BorderSide(color: tday.authoringHeaderBg, width: 1.5),
      ),
    );
  }
}

/// One-tap preset chips for authoring forms.
class TdayAuthoringQuickChips extends StatelessWidget {
  const TdayAuthoringQuickChips({
    super.key,
    required this.labels,
    required this.onTap,
  });

  final List<String> labels;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final tt = Theme.of(context).textTheme;

    return Wrap(
      spacing: TdaySpace.s8,
      runSpacing: TdaySpace.s8,
      children: [
        for (final label in labels)
          ActionChip(
            backgroundColor: tday.authoringFieldBg,
            side: BorderSide(color: tday.authoringCardBorder),
            label: Text(
              label,
              style: tt.labelSmall?.copyWith(color: tday.authoringCardFg),
            ),
            onPressed: () => onTap(label),
          ),
      ],
    );
  }
}
