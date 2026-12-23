import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Smooth horizontal swipe + directional slide/fade tab view that works inside
/// outer vertical `ListView`s with dynamic content heights.
class TdaySwipeTabView extends StatefulWidget {
  const TdaySwipeTabView({
    super.key,
    required this.selectedIndex,
    required this.tabCount,
    required this.onSelectIndex,
    required this.child,
    this.enabled,
  });

  final int selectedIndex;
  final int tabCount;
  final ValueChanged<int> onSelectIndex;
  final Widget child;
  final bool? enabled;

  @override
  State<TdaySwipeTabView> createState() => _TdaySwipeTabViewState();
}

class _TdaySwipeTabViewState extends State<TdaySwipeTabView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _snapCtrl;
  Animation<double>? _snapAnim;
  double _dragOffset = 0;
  int _direction = 1;

  static const Duration _transitionDuration = Duration(milliseconds: 240);
  static const Duration _sizeDuration = Duration(milliseconds: 220);
  static const Duration _snapDuration = Duration(milliseconds: 180);

  @override
  void initState() {
    super.initState();
    _snapCtrl = AnimationController(vsync: this, duration: _snapDuration)
      ..addListener(() {
        if (_snapAnim != null && mounted) {
          setState(() => _dragOffset = _snapAnim!.value);
        }
      });
  }

  @override
  void didUpdateWidget(covariant TdaySwipeTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      _direction = widget.selectedIndex >= oldWidget.selectedIndex ? 1 : -1;
      _snapCtrl.stop();
      _dragOffset = 0;
    }
  }

  @override
  void dispose() {
    _snapCtrl.dispose();
    super.dispose();
  }

  void _animateBackToZero(Duration duration) {
    if (duration == Duration.zero || _dragOffset == 0) {
      setState(() => _dragOffset = 0);
      return;
    }
    _snapCtrl.duration = duration;
    _snapAnim = Tween<double>(
      begin: _dragOffset,
      end: 0,
    ).animate(CurvedAnimation(parent: _snapCtrl, curve: Curves.easeOutCubic));
    _snapCtrl.forward(from: 0);
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    _snapCtrl.stop();
    final next = _dragOffset + details.delta.dx;
    final atStartEdge = widget.selectedIndex <= 0 && next > 0;
    final atEndEdge = widget.selectedIndex >= widget.tabCount - 1 && next < 0;
    final factor = (atStartEdge || atEndEdge) ? 0.28 : 0.72;
    setState(() {
      _dragOffset = (_dragOffset + details.delta.dx * factor).clamp(
        -140.0,
        140.0,
      );
    });
  }

  void _onHorizontalDragEnd(
    DragEndDetails details,
    double width,
    Duration snapDuration,
  ) {
    final vx = details.velocity.pixelsPerSecond.dx;
    final threshold = (width * 0.20).clamp(48.0, 110.0);
    var deltaTab = 0;
    if (vx < -260 || _dragOffset < -threshold) {
      deltaTab = 1;
    } else if (vx > 260 || _dragOffset > threshold) {
      deltaTab = -1;
    }
    final nextIndex = widget.selectedIndex + deltaTab;
    if (deltaTab != 0 && nextIndex >= 0 && nextIndex < widget.tabCount) {
      HapticFeedback.selectionClick();
      _direction = deltaTab;
      setState(() => _dragOffset = 0);
      widget.onSelectIndex(nextIndex);
      return;
    }
    _animateBackToZero(snapDuration);
  }

  @override
  Widget build(BuildContext context) {
    final isEnabled =
        widget.enabled ?? (MediaQuery.sizeOf(context).width < 1024);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final switchDuration = disableAnimations
        ? Duration.zero
        : _transitionDuration;
    final sizeDuration = disableAnimations ? Duration.zero : _sizeDuration;
    final snapDuration = disableAnimations ? Duration.zero : _snapDuration;

    final animatedContent = ClipRect(
      child: AnimatedSize(
        duration: sizeDuration,
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: AnimatedSwitcher(
          duration: switchDuration,
          reverseDuration: switchDuration,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (currentChild, previousChildren) => Stack(
            alignment: Alignment.topCenter,
            children: [...previousChildren, ?currentChild],
          ),
          transitionBuilder: (child, animation) {
            final isIncoming = child.key == widget.child.key;
            final beginOffset = isIncoming
                ? Offset(_direction * 0.12, 0)
                : Offset(-_direction * 0.12, 0);
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: beginOffset,
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            );
          },
          child: widget.child,
        ),
      ),
    );

    if (!isEnabled || widget.tabCount <= 1) {
      return animatedContent;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragUpdate: _onHorizontalDragUpdate,
          onHorizontalDragEnd: (details) =>
              _onHorizontalDragEnd(details, width, snapDuration),
          onHorizontalDragCancel: () => _animateBackToZero(snapDuration),
          child: Transform.translate(
            offset: Offset(_dragOffset, 0),
            child: animatedContent,
          ),
        );
      },
    );
  }
}
