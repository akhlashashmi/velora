import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Collapsible floating header sliver that smoothly fades, scales, and slides
/// out when scrolling down and snaps back when scrolling up.
class FloatingScrollHeaderDelegate extends SliverPersistentHeaderDelegate {
  FloatingScrollHeaderDelegate({
    required this.vsync,
    required this.snapConfig,
    required this.child,
    this.height = 64,
    this.rebuildKey,
  });

  final double height;
  @override
  final TickerProvider vsync;
  final FloatingHeaderSnapConfiguration snapConfig;
  final Widget child;
  final Object? rebuildKey;

  @override
  double get minExtent => 0;

  @override
  double get maxExtent => height;

  @override
  FloatingHeaderSnapConfiguration? get snapConfiguration => snapConfig;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final progress = (shrinkOffset / height).clamp(0.0, 1.0);
    final eased = Curves.easeOutCubic.transform(progress);
    final opacity = (1.0 - Curves.easeIn.transform(progress)).clamp(0.0, 1.0);
    final scale = 1.0 - (0.06 * eased);
    final translateY = -12.0 * eased;

    return ClipRect(
      child: OverflowBox(
        minHeight: height,
        maxHeight: height,
        alignment: Alignment.topCenter,
        child: IgnorePointer(
          ignoring: progress > 0.65,
          child: Transform.translate(
            offset: Offset(0, translateY),
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.center,
              child: Opacity(opacity: opacity, child: child),
            ),
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant FloatingScrollHeaderDelegate oldDelegate) =>
      oldDelegate.rebuildKey != rebuildKey ||
      oldDelegate.height != height ||
      oldDelegate.vsync != vsync ||
      oldDelegate.snapConfig != snapConfig;
}

/// Staggered fade + slide + scale entrance used for list cards and sections.
class StaggeredCardEntrance extends StatelessWidget {
  const StaggeredCardEntrance({
    super.key,
    required this.index,
    required this.child,
  });

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;

    final delayMs = index.clamp(0, 8) * 28;
    const baseMs = 280;
    final totalMs = baseMs + delayMs;
    final start = delayMs / totalMs;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: totalMs),
      curve: Interval(start, 1.0, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - value)),
          child: Transform.scale(
            scale: 0.975 + 0.025 * value,
            alignment: Alignment.center,
            child: child,
          ),
        ),
      ),
    );
  }
}
