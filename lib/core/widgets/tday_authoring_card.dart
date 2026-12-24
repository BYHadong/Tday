import 'package:flutter/services.dart';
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
      builder: (ctx) => SafeArea(
        child: Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(TdaySpace.s24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600, maxHeight: 760),
            child: builder(ctx),
          ),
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

/// Unified Soft Glass + Aurora card-based authoring shell with luminous icon
/// badge, single enlarged `ESC` button, scrollable section cards, and pinned footer.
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
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final onHero = Theme.of(context).brightness == Brightness.dark
        ? tday.authoringHeaderFg
        : cs.onPrimary;
    void closeAction() => (onCancel ?? () => Navigator.of(context).pop())();

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): closeAction},
      child: Focus(
        autofocus: true,
        child: Container(
          decoration: BoxDecoration(
            color: tday.authoringBackdrop,
            borderRadius: BorderRadius.circular(TdaySpace.s24),
            border: Border.all(color: tday.authoringCardBorder),
            boxShadow: [
              BoxShadow(
                color: cs.shadow.withValues(alpha: 0.14),
                blurRadius: 36,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(TdaySpace.s24),
            child: Material(
              color: tday.authoringBackdrop,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SoftGlassAuroraHeader(
                    heroIcon: heroIcon,
                    title: title,
                    subtitle: subtitle,
                    headerTrailing: headerTrailing,
                    showGrabber: isMobile,
                    onHero: onHero,
                    onClose: closeAction,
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
                    child: SafeArea(
                      top: false,
                      left: false,
                      right: false,
                      child: Padding(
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
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerRight,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      OutlinedButton(
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(80, 42),
                                          foregroundColor: cs.onSurface,
                                          side: BorderSide(
                                            color: cs.outlineVariant,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              TdayRadius.lg,
                                            ),
                                          ),
                                        ),
                                        onPressed: closeAction,
                                        child: Text(
                                          cancelLabel,
                                          style: tt.labelLarge?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: TdaySpace.s8),
                                      _LuminousPrimaryCtaButton(
                                        label: submitLabel,
                                        onHero: onHero,
                                        onPressed: onSubmit,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SoftGlassAuroraHeader extends StatelessWidget {
  const _SoftGlassAuroraHeader({
    required this.heroIcon,
    required this.title,
    this.subtitle,
    this.headerTrailing,
    required this.showGrabber,
    required this.onHero,
    required this.onClose,
  });

  final IconData heroIcon;
  final String title;
  final String? subtitle;
  final Widget? headerTrailing;
  final bool showGrabber;
  final Color onHero;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final tt = Theme.of(context).textTheme;

    return ClipRect(
      child: Container(
        decoration: BoxDecoration(
          color: tday.authoringHeaderBg,
          border: Border(bottom: BorderSide(color: tday.authoringCardBorder)),
        ),
        child: Stack(
          children: [
            Positioned(
              left: -36,
              top: -36,
              child: Container(
                width: 180,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      tday.heroGradientStart.withValues(alpha: 0.14),
                      tday.heroGradientStart.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              right: -28,
              top: -28,
              child: Container(
                width: 170,
                height: 110,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      tday.heroGradientEnd.withValues(alpha: 0.13),
                      tday.heroGradientEnd.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                TdaySpace.s16,
                showGrabber ? TdaySpace.s8 : TdaySpace.s16,
                TdaySpace.s16,
                TdaySpace.s16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showGrabber) ...[
                    Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: TdaySpace.s8),
                      decoration: BoxDecoration(
                        color: tday.authoringCardBorder,
                        borderRadius: BorderRadius.circular(TdayRadius.full),
                      ),
                    ),
                  ],
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              tday.heroGradientStart,
                              tday.heroGradientMid,
                              tday.heroGradientEnd,
                            ],
                          ),
                          borderRadius: BorderRadius.circular(TdayRadius.lg),
                          boxShadow: [
                            BoxShadow(
                              color: tday.heroGradientStart.withValues(
                                alpha: 0.22,
                              ),
                              blurRadius: 12,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Icon(heroIcon, color: onHero, size: 22),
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
                              const SizedBox(height: 2),
                              Text(
                                subtitle!,
                                style: tt.bodySmall?.copyWith(
                                  color: tday.authoringCardMutedFg,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (headerTrailing != null) ...[
                        const SizedBox(width: TdaySpace.s8),
                        headerTrailing!,
                      ],
                      const SizedBox(width: TdaySpace.s8),
                      _EscCloseButton(onPressed: onClose),
                    ],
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

class _EscCloseButton extends StatelessWidget {
  const _EscCloseButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final tt = Theme.of(context).textTheme;

    return Tooltip(
      message: '닫기 (ESC)',
      child: Semantics(
        button: true,
        label: '닫기',
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 68, minHeight: 48),
            child: Center(
              child: Container(
                width: 68,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tday.escBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: tday.escBorder, width: 1.5),
                ),
                child: Text(
                  'ESC',
                  style: tt.titleSmall?.copyWith(
                    fontSize: 15,
                    color: tday.escFg,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LuminousPrimaryCtaButton extends StatelessWidget {
  const _LuminousPrimaryCtaButton({
    required this.label,
    required this.onHero,
    required this.onPressed,
  });

  final String label;
  final Color onHero;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final enabled = onPressed != null;

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(TdayRadius.lg),
          child: Ink(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: TdaySpace.s16),
            decoration: BoxDecoration(
              gradient: enabled
                  ? LinearGradient(
                      colors: [tday.heroGradientStart, tday.ctaGradientEnd],
                    )
                  : null,
              color: enabled ? null : cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(TdayRadius.lg),
              border: Border.all(
                color: enabled ? tday.luminousBorder : cs.outlineVariant,
              ),
              boxShadow: enabled
                  ? [
                      BoxShadow(
                        color: tday.heroGradientStart.withValues(alpha: 0.2),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: Center(
              child: Text(
                label,
                style: tt.labelLarge?.copyWith(
                  color: enabled ? onHero : cs.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Soft Coral destructive button placed at the left of the modal footer.
class TdayAuthoringDestructiveButton extends StatelessWidget {
  const TdayAuthoringDestructiveButton({
    super.key,
    required this.label,
    this.tooltip,
    required this.onPressed,
  });

  final String label;
  final String? tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final tt = Theme.of(context).textTheme;

    return Tooltip(
      message: tooltip ?? label,
      child: Semantics(
        button: true,
        label: tooltip ?? label,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(
              horizontal: TdaySpace.s12,
              vertical: TdaySpace.s8,
            ),
            decoration: BoxDecoration(
              color: tday.destructiveBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: tday.destructiveBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.delete_outline, size: 16, color: tday.destructiveFg),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: tt.labelMedium?.copyWith(
                    color: tday.destructiveFg,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Mint-to-Sky AI confidence progress bar paired with an on-device privacy shield pill.
class TdayAiConfidenceShieldBar extends StatelessWidget {
  const TdayAiConfidenceShieldBar({
    super.key,
    required this.label,
    required this.percent,
    this.shieldLabel = '🔒 온디바이스 LLM · 외부 전송 0건',
  });

  final String label;
  final int percent;
  final String shieldLabel;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final clamped = percent.clamp(0, 100);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s12,
        vertical: TdaySpace.s8,
      ),
      decoration: BoxDecoration(
        color: tday.authoringFieldBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tday.authoringCardBorder),
      ),
      child: Wrap(
        spacing: TdaySpace.s12,
        runSpacing: TdaySpace.s8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: TdaySpace.s8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                label,
                style: tt.labelSmall?.copyWith(
                  color: tday.authoringCardMutedFg,
                ),
              ),
              Text(
                '$clamped%',
                style: tt.labelMedium?.tabular.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(
                width: 96,
                height: 8,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(TdayRadius.full),
                  child: Stack(
                    children: [
                      Container(color: cs.surfaceContainerHighest),
                      FractionallySizedBox(
                        widthFactor: clamped / 100.0,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                tday.heroGradientMid,
                                tday.heroGradientStart,
                              ],
                            ),
                            borderRadius: BorderRadius.circular(
                              TdayRadius.full,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: tday.shieldBg,
              borderRadius: BorderRadius.circular(TdayRadius.full),
              border: Border.all(color: tday.shieldBorder),
            ),
            child: Text(
              shieldLabel,
              style: tt.labelSmall?.copyWith(
                color: tday.shieldFg,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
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
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Material(
      color: tday.authoringCardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TdayRadius.xl),
        side: BorderSide(color: tday.authoringCardBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: TdaySpace.s8,
                    runSpacing: TdaySpace.s4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: 18, color: cs.primary),
                          const SizedBox(width: TdaySpace.s8),
                          Flexible(
                            child: Text(
                              title,
                              style: tt.titleSmall?.copyWith(
                                color: tday.authoringCardFg,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (badgeText != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: TdaySpace.s8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: tday.authoringAccentBg,
                            borderRadius: BorderRadius.circular(
                              TdayRadius.full,
                            ),
                          ),
                          child: Text(
                            badgeText!,
                            style: tt.labelSmall?.copyWith(
                              color: tday.authoringAccentFg,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: TdaySpace.s8),
                  trailing!,
                ],
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
            child,
          ],
        ),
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
    final cs = Theme.of(context).colorScheme;
    final bg = isSelected ? tday.authoringAccentBg : tday.authoringFieldBg;
    final fg = isSelected ? tday.authoringAccentFg : tday.authoringCardFg;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(TdayRadius.lg),
      child: Container(
        padding: const EdgeInsets.symmetric(
          vertical: TdaySpace.s8,
          horizontal: TdaySpace.s8,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(TdayRadius.lg),
          border: Border.all(
            color: isSelected ? cs.primary : tday.authoringCardBorder,
            width: isSelected ? 1.5 : 1,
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
              isSelected ? '✓ ${option.label}' : option.label,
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
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Wrap(
      spacing: TdaySpace.s8,
      runSpacing: TdaySpace.s8,
      children: [
        for (final cat in categories)
          InkWell(
            onTap: () => onSelected(cat),
            borderRadius: BorderRadius.circular(TdayRadius.full),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: TdaySpace.s12,
                vertical: TdaySpace.s8,
              ),
              decoration: BoxDecoration(
                color: cat.id == selectedId
                    ? tday.authoringAccentBg
                    : tday.authoringFieldBg,
                borderRadius: BorderRadius.circular(TdayRadius.full),
                border: Border.all(
                  color: cat.id == selectedId
                      ? cs.primary
                      : tday.authoringCardBorder,
                  width: cat.id == selectedId ? 1.5 : 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (cat.id == selectedId) ...[
                    Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: tday.authoringAccentFg,
                    ),
                    const SizedBox(width: 4),
                  ] else ...[
                    TdayCategoryBadgeAvatar(
                      tone: cat.tone,
                      iconName: cat.iconName,
                      categoryName: cat.name,
                      size: 22,
                    ),
                    const SizedBox(width: TdaySpace.s8),
                  ],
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
        borderSide: BorderSide(color: tday.authoringCardBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(TdayRadius.md),
        borderSide: BorderSide(color: tday.authoringCardBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(TdayRadius.md),
        borderSide: BorderSide(color: tday.authoringHeaderBg, width: 2),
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
