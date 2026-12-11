import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import 'app_page.dart';

/// Base shimmer block matching Velora's obsidian dark & light surface tones.
class VeloraShimmerBox extends StatelessWidget {
  const VeloraShimmerBox({
    super.key,
    required this.height,
    this.width,
    this.radius = 6,
    this.isCircle = false,
  });

  final double height;
  final double? width;
  final double radius;
  final bool isCircle;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = isDark
        ? Colors.white.withValues(alpha: 0.065)
        : Colors.black.withValues(alpha: 0.065);
    final shimmerColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.white.withValues(alpha: 0.45);

    return Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: baseColor,
            shape: isCircle ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: isCircle ? null : BorderRadius.circular(radius),
          ),
        )
        .animate(onPlay: (controller) => controller.repeat())
        .shimmer(duration: 1350.ms, color: shimmerColor);
  }
}

/// Exact-sized shimmer skeleton matching a Drawer history item row (minHeight: 38).
class DrawerHistoryShimmerRow extends StatelessWidget {
  const DrawerHistoryShimmerRow({super.key, this.widthFactor = 0.78});

  final double widthFactor;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 38),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: widthFactor,
            child: const VeloraShimmerBox(height: 14, radius: 6),
          ),
        ),
      ),
    );
  }
}

/// Exact-sized shimmer list for Drawer history initial loading.
class DrawerHistoryShimmerList extends StatelessWidget {
  const DrawerHistoryShimmerList({super.key, this.count = 6});

  final int count;

  static const List<double> _widths = [0.84, 0.66, 0.78, 0.56, 0.72, 0.62];

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < count; i++)
          DrawerHistoryShimmerRow(widthFactor: _widths[i % _widths.length]),
      ],
    );
  }
}

/// Exact-sized shimmer skeleton matching `_ConversationCard` inside `PagePanel`.
class ConversationCardShimmerRow extends StatelessWidget {
  const ConversationCardShimmerRow({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PagePanel(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const VeloraShimmerBox(width: 40, height: 40, radius: 12),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FractionallySizedBox(
                    widthFactor: 0.52,
                    child: VeloraShimmerBox(height: 14, radius: 5),
                  ),
                  SizedBox(height: 6),
                  FractionallySizedBox(
                    widthFactor: 0.70,
                    child: VeloraShimmerBox(height: 11, radius: 4),
                  ),
                  SizedBox(height: 10),
                  FractionallySizedBox(
                    widthFactor: 0.94,
                    child: VeloraShimmerBox(height: 12, radius: 4),
                  ),
                  SizedBox(height: 5),
                  FractionallySizedBox(
                    widthFactor: 0.68,
                    child: VeloraShimmerBox(height: 12, radius: 4),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            const VeloraShimmerBox(width: 34, height: 11, radius: 4),
          ],
        ),
      ),
    );
  }
}

/// Exact-sized shimmer list for `ConversationHistoryScreen`.
class ConversationCardShimmerList extends StatelessWidget {
  const ConversationCardShimmerList({super.key, this.count = 5});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: AppPage.contentPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: VeloraShimmerBox(width: 64, height: 12, radius: 4),
          ),
          for (var i = 0; i < count; i++) const ConversationCardShimmerRow(),
        ],
      ),
    );
  }
}

/// Exact-sized shimmer skeleton matching `_ReminderCard` in `RemindersScreen`.
class ReminderCardShimmerRow extends StatelessWidget {
  const ReminderCardShimmerRow({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withValues(alpha: 0.035)
              : Colors.black.withValues(alpha: 0.025),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.07)
                : Colors.black.withValues(alpha: 0.06),
          ),
        ),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: 1),
              child: VeloraShimmerBox(width: 22, height: 22, isCircle: true),
            ),
            SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FractionallySizedBox(
                    widthFactor: 0.62,
                    child: VeloraShimmerBox(height: 15, radius: 5),
                  ),
                  SizedBox(height: 10),
                  Row(
                    children: [
                      VeloraShimmerBox(width: 126, height: 24, radius: 12),
                      SizedBox(width: 8),
                      VeloraShimmerBox(width: 64, height: 24, radius: 12),
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(width: 10),
            Padding(
              padding: EdgeInsets.only(top: 4),
              child: VeloraShimmerBox(width: 14, height: 18, radius: 4),
            ),
          ],
        ),
      ),
    );
  }
}

/// Exact-sized shimmer list for `RemindersScreen` initial load.
class ReminderCardShimmerList extends StatelessWidget {
  const ReminderCardShimmerList({super.key, this.count = 5});

  final int count;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppPage.contentPadding,
      physics: const NeverScrollableScrollPhysics(),
      children: [
        const Row(
          children: [
            VeloraShimmerBox(width: 58, height: 32, radius: 16),
            SizedBox(width: 8),
            VeloraShimmerBox(width: 102, height: 32, radius: 16),
            SizedBox(width: 8),
            VeloraShimmerBox(width: 72, height: 32, radius: 16),
            SizedBox(width: 8),
            VeloraShimmerBox(width: 62, height: 32, radius: 16),
          ],
        ),
        const SizedBox(height: 20),
        const Align(
          alignment: Alignment.centerLeft,
          child: VeloraShimmerBox(width: 138, height: 13, radius: 4),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < count; i++) const ReminderCardShimmerRow(),
      ],
    );
  }
}

/// Exact-sized shimmer skeleton matching a chat / conversation detail turn.
class TranscriptTurnShimmerRow extends StatelessWidget {
  const TranscriptTurnShimmerRow({
    super.key,
    this.isAssistant = true,
  });

  final bool isAssistant;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              VeloraShimmerBox(
                width: isAssistant ? 108 : 34,
                height: 12,
                radius: 4,
              ),
              const SizedBox(width: 8),
              const VeloraShimmerBox(width: 34, height: 10, radius: 4),
            ],
          ),
          const SizedBox(height: 8),
          FractionallySizedBox(
            widthFactor: isAssistant ? 0.92 : 0.72,
            child: const VeloraShimmerBox(height: 14, radius: 5),
          ),
          if (isAssistant) ...[
            const SizedBox(height: 6),
            const FractionallySizedBox(
              widthFactor: 0.68,
              child: VeloraShimmerBox(height: 14, radius: 5),
            ),
          ],
        ],
      ),
    );
  }
}

/// Exact-sized shimmer list for `ConversationDetailScreen` initial load.
class TranscriptTurnShimmerList extends StatelessWidget {
  const TranscriptTurnShimmerList({super.key, this.count = 5});

  final int count;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: AppPage.contentPadding,
      physics: const NeverScrollableScrollPhysics(),
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 24),
          child: PagePanel(
            child: Row(
              children: [
                VeloraShimmerBox(width: 40, height: 40, radius: 12),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FractionallySizedBox(
                        widthFactor: 0.54,
                        child: VeloraShimmerBox(height: 14, radius: 5),
                      ),
                      SizedBox(height: 6),
                      FractionallySizedBox(
                        widthFactor: 0.68,
                        child: VeloraShimmerBox(height: 12, radius: 4),
                      ),
                      SizedBox(height: 5),
                      FractionallySizedBox(
                        widthFactor: 0.40,
                        child: VeloraShimmerBox(height: 11, radius: 4),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        for (var i = 0; i < count; i++)
          TranscriptTurnShimmerRow(isAssistant: i.isOdd),
      ],
    );
  }
}
