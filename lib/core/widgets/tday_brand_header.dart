import 'package:material_ui/material_ui.dart';

import '../../theme/tday_theme.dart';

/// Marks widgets rendered inside the desktop [TdayShell] (>= 1024px) so
/// routed screens avoid duplicating the shell's 72px Top Utility Bar title.
class TdayDesktopShellScope extends InheritedWidget {
  const TdayDesktopShellScope({super.key, required super.child});

  static bool isActive(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<TdayDesktopShellScope>() !=
        null;
  }

  @override
  bool updateShouldNotify(TdayDesktopShellScope oldWidget) => false;
}

/// Tday rounded app icon paired with the `Tday` wordmark.
class TdayBrandHeader extends StatelessWidget {
  const TdayBrandHeader({super.key, this.iconSize = 28});

  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(TdayRadius.md),
          child: Image.asset(
            'assets/icon/icon_rounded.png',
            width: iconSize,
            height: iconSize,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Container(
              width: iconSize,
              height: iconSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: cs.primary,
                borderRadius: BorderRadius.circular(TdayRadius.md),
              ),
              child: Icon(
                Icons.today_rounded,
                size: iconSize * 0.62,
                color: cs.onPrimary,
              ),
            ),
          ),
        ),
        const SizedBox(width: TdaySpace.s8),
        Text(
          'Tday',
          style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

/// Luminous AI Quick Capture CTA matching Figma `AI Quick Capture CTA` (`88:309`).
class TdayAiQuickCaptureButton extends StatelessWidget {
  const TdayAiQuickCaptureButton({
    super.key,
    required this.label,
    required this.tooltip,
    required this.onPressed,
    this.expand = false,
  });

  final String label;
  final String tooltip;
  final VoidCallback onPressed;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final onHero = Theme.of(context).brightness == Brightness.dark
        ? tday.authoringHeaderFg
        : cs.onPrimary;

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(TdayRadius.full),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 38, minWidth: 48),
              child: Ink(
                padding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(TdayRadius.full),
                  border: Border.all(
                    color: onHero.withValues(alpha: 0.22),
                    width: 1,
                  ),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [tday.heroGradientStart, tday.heroGradientEnd],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: tday.heroGradientStart.withValues(alpha: 0.26),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: onHero.withValues(alpha: 0.22),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.auto_awesome, size: 13, color: onHero),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.labelLarge?.copyWith(
                          color: onHero,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
