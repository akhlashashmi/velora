import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../agent/agent_providers.dart';
import '../data/database.dart';
import '../data/reminder_repository.dart';
import '../theme/app_colors.dart';
import '../widgets/app_page.dart';
import '../widgets/app_snackbar.dart';
import '../widgets/velora_shimmer.dart';

enum _ItemFilter { all, reminders, tasks, completed }

/// Displays unified Tasks (reference-only, no alert) and Timed Reminders.
class RemindersScreen extends ConsumerStatefulWidget {
  const RemindersScreen({super.key});

  @override
  ConsumerState<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends ConsumerState<RemindersScreen> {
  static const int _pageSize = 15;

  late final ScrollController _scrollController;
  _ItemFilter _filter = _ItemFilter.all;
  int _visibleLimit = _pageSize;
  bool _loadingMore = false;
  int _totalFilteredCount = 0;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController()..addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _loadingMore) return;
    if (_visibleLimit >= _totalFilteredCount) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 200) {
      setState(() => _loadingMore = true);
      Future<void>.delayed(const Duration(milliseconds: 140), () {
        if (!mounted) return;
        setState(() {
          _visibleLimit += _pageSize;
          _loadingMore = false;
        });
      });
    }
  }

  void _selectFilter(_ItemFilter next) {
    if (_filter == next) return;
    HapticFeedback.selectionClick();
    setState(() {
      _filter = next;
      _visibleLimit = _pageSize;
      _loadingMore = false;
    });
  }

  String _formatFriendlyDateTime(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final targetDay = DateTime(local.year, local.month, local.day);
    final dayDiff = targetDay.difference(today).inDays;

    final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final mm = local.minute.toString().padLeft(2, '0');
    final amPm = local.hour >= 12 ? 'PM' : 'AM';
    final timeStr = '$hour12:$mm $amPm';

    if (dayDiff == 0) return 'Today · $timeStr';
    if (dayDiff == 1) return 'Tomorrow · $timeStr';
    if (dayDiff == -1) return 'Yesterday · $timeStr';

    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final monthStr = months[(local.month - 1).clamp(0, 11)];
    final yearSuffix = local.year == now.year ? '' : ' ${local.year}';
    return '$monthStr ${local.day}$yearSuffix · $timeStr';
  }

  Future<void> _openCreateSheet() async {
    HapticFeedback.lightImpact();
    final outcome = await showModalBottomSheet<ReminderCreateOutcome>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (_) => const _CreateTaskReminderSheet(),
    );

    if (!mounted || outcome == null) return;

    final title = outcome.reminder.title;
    if (outcome.deduplicated) {
      AppSnackbar.showInfo(context, '"$title" is already in your list.');
    } else if (outcome.permissionError != null) {
      AppSnackbar.showInfo(
        context,
        'Saved "$title". Grant Notifications & Exact Alarms to receive alerts on time.',
      );
    } else {
      AppSnackbar.showSuccess(
        context,
        outcome.reminder.hasAlert ? 'Reminder saved.' : 'Task saved.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final remindersAsync = ref.watch(remindersStreamProvider);
    final permAsync = ref.watch(toolPermissionStatusProvider);

    return AppPage(
      title: 'Tasks & Reminders',
      actions: [
        PageIconButton(
          icon: Icons.tune_rounded,
          tooltip: 'Tools & permissions',
          onPressed: () => context.push('/settings/tools'),
        ),
      ],
      floatingActionButton: _VeloraFab(onPressed: _openCreateSheet),
      body: remindersAsync.when(
        loading: () => const ReminderCardShimmerList(count: 5),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 72),
            child: PageMessage(
              icon: Icons.error_outline_rounded,
              title: 'Could not load items',
              message: '$err',
            ),
          ),
        ),
        data: (items) {
          final pendingPerm = items
              .where(
                (r) => r.status == ReminderStatus.pendingPermission && r.hasAlert,
              )
              .toList();
          final upcomingReminders = items
              .where((r) => r.status == ReminderStatus.scheduled && r.hasAlert)
              .toList();
          final openTasks = items
              .where((r) => r.status != ReminderStatus.completed && r.isTaskOnly)
              .toList();
          final completed = items
              .where((r) => r.status == ReminderStatus.completed)
              .toList();

          final permStatus = permAsync.asData?.value;
          final showNotifWarning =
              permStatus != null &&
              permStatus.supported &&
              !permStatus.notificationsGranted;
          final showExactWarning =
              permStatus != null &&
              permStatus.supported &&
              permStatus.notificationsGranted &&
              !permStatus.exactAlarmsGranted &&
              (pendingPerm.isNotEmpty || upcomingReminders.isNotEmpty);

          final sections = <({
            String label,
            List<Reminder> items,
            bool isTaskSection,
            bool isCompletedSection,
          })>[
            if ((_filter == _ItemFilter.all || _filter == _ItemFilter.reminders) &&
                pendingPerm.isNotEmpty)
              (
                label: 'Waiting for permission',
                items: pendingPerm,
                isTaskSection: false,
                isCompletedSection: false,
              ),
            if ((_filter == _ItemFilter.all || _filter == _ItemFilter.reminders) &&
                upcomingReminders.isNotEmpty)
              (
                label: 'Upcoming reminders',
                items: upcomingReminders,
                isTaskSection: false,
                isCompletedSection: false,
              ),
            if ((_filter == _ItemFilter.all || _filter == _ItemFilter.tasks) &&
                openTasks.isNotEmpty)
              (
                label: 'Tasks',
                items: openTasks,
                isTaskSection: true,
                isCompletedSection: false,
              ),
            if ((_filter == _ItemFilter.all || _filter == _ItemFilter.completed) &&
                completed.isNotEmpty)
              (
                label: 'Completed',
                items: completed,
                isTaskSection: false,
                isCompletedSection: true,
              ),
          ];

          _totalFilteredCount = sections.fold<int>(
            0,
            (sum, s) => sum + s.items.length,
          );
          var remaining = _visibleLimit;
          final paginatedWidgets = <Widget>[];
          for (final section in sections) {
            if (remaining <= 0) break;
            final slice = section.items.take(remaining).toList(growable: false);
            remaining -= slice.length;
            paginatedWidgets.add(PageSectionLabel(section.label));
            for (final r in slice) {
              final timeLabel = section.isTaskSection
                  ? 'No alert'
                  : (section.isCompletedSection
                        ? (r.hasAlert
                              ? _formatFriendlyDateTime(r.triggerAt)
                              : 'Task')
                        : _formatFriendlyDateTime(r.triggerAt));
              paginatedWidgets.add(
                _ReminderCard(reminder: r, timeLabel: timeLabel),
              );
              paginatedWidgets.add(const SizedBox(height: 10));
            }
            paginatedWidgets.add(const SizedBox(height: 8));
          }
          final hasMore = _totalFilteredCount > _visibleLimit;
          final isFilteredEmpty = _isFilteredViewEmpty(
            pendingPerm: pendingPerm,
            upcomingReminders: upcomingReminders,
            openTasks: openTasks,
            completed: completed,
          );

          final allCount =
              upcomingReminders.length + pendingPerm.length + openTasks.length;
          final remindersCount = upcomingReminders.length + pendingPerm.length;
          final tasksCount = openTasks.length;
          final doneCount = completed.length;

          return CustomScrollView(
            controller: _scrollController,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              if (showNotifWarning)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  sliver: SliverToBoxAdapter(
                    child: _PermissionBanner(
                      icon: Icons.notifications_off_outlined,
                      title: 'Notifications are turned off',
                      message:
                          'Enable notifications so Velora can alert you when reminders are due.',
                      actionLabel: 'Allow',
                      onAction: () async {
                        await ref
                            .read(permissionCoordinatorProvider)
                            .requestNotificationPermission();
                        await ref
                            .read(reminderRepositoryProvider)
                            .activatePendingPermissionReminders();
                        ref.invalidate(toolPermissionStatusProvider);
                      },
                    ),
                  ),
                )
              else if (showExactWarning || pendingPerm.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  sliver: SliverToBoxAdapter(
                    child: _PermissionBanner(
                      icon: Icons.alarm_off_rounded,
                      title: 'Exact alarm access needed',
                      message:
                          'Grant Alarms & reminders access so timed reminders fire on the exact minute.',
                      actionLabel: 'Allow',
                      onAction: () async {
                        await ref
                            .read(permissionCoordinatorProvider)
                            .requestExactAlarmPermission();
                        await ref
                            .read(reminderRepositoryProvider)
                            .activatePendingPermissionReminders();
                        ref.invalidate(toolPermissionStatusProvider);
                      },
                    ),
                  ),
                ),

              // Receding filter bar: glides behind the rising list on scroll up,
              // springs smoothly back into view when scrolling down.
              SliverPersistentHeader(
                floating: true,
                delegate: _RecedingFilterBarDelegate(
                  selectedFilter: _filter,
                  allCount: allCount,
                  remindersCount: remindersCount,
                  tasksCount: tasksCount,
                  doneCount: doneCount,
                  onSelect: _selectFilter,
                ),
              ),

              if (items.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(28, 0, 28, 72),
                      child: PageMessage(
                        icon: Icons.checklist_rounded,
                        title: 'Nothing scheduled yet',
                        message:
                            'Tap + below to add a task or reminder, or ask Velora—"Remind me at 11 AM tomorrow to pay the bill."',
                      ),
                    ),
                  ),
                )
              else if (isFilteredEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(28, 0, 28, 72),
                      child: PageMessage(
                        icon: Icons.inbox_outlined,
                        title: 'Nothing in this view',
                        message: 'Switch filters or tap + below to add a new item.',
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      ...paginatedWidgets,
                      if (hasMore) ...const [
                        ReminderCardShimmerRow(),
                        ReminderCardShimmerRow(),
                      ],
                    ]),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  bool _isFilteredViewEmpty({
    required List<Reminder> pendingPerm,
    required List<Reminder> upcomingReminders,
    required List<Reminder> openTasks,
    required List<Reminder> completed,
  }) {
    return switch (_filter) {
      _ItemFilter.all =>
        pendingPerm.isEmpty &&
            upcomingReminders.isEmpty &&
            openTasks.isEmpty &&
            completed.isEmpty,
      _ItemFilter.reminders =>
        pendingPerm.isEmpty && upcomingReminders.isEmpty,
      _ItemFilter.tasks => openTasks.isEmpty,
      _ItemFilter.completed => completed.isEmpty,
    };
  }
}

/// Custom SliverPersistentHeaderDelegate that scales down, subtly drifts back,
/// and fades the filter chip row as the list scrolls upward over it.
class _RecedingFilterBarDelegate extends SliverPersistentHeaderDelegate {
  _RecedingFilterBarDelegate({
    required this.selectedFilter,
    required this.allCount,
    required this.remindersCount,
    required this.tasksCount,
    required this.doneCount,
    required this.onSelect,
  });

  final _ItemFilter selectedFilter;
  final int allCount;
  final int remindersCount;
  final int tasksCount;
  final int doneCount;
  final ValueChanged<_ItemFilter> onSelect;

  static const double _barHeight = 56.0;

  @override
  double get maxExtent => _barHeight;

  @override
  double get minExtent => 0.0;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final progress = (shrinkOffset / _barHeight).clamp(0.0, 1.0);
    final eased = Curves.easeOutCubic.transform(progress);
    final scale = lerpDouble(1.0, 0.92, eased) ?? 1.0;
    final translateY = lerpDouble(0.0, -6.0, eased) ?? 0.0;
    final opacity = (1.0 - progress * 1.18).clamp(0.0, 1.0);

    return ClipRect(
      child: OverflowBox(
        minHeight: _barHeight,
        maxHeight: _barHeight,
        alignment: Alignment.topCenter,
        child: IgnorePointer(
          ignoring: progress > 0.65,
          child: Transform.translate(
            offset: Offset(0, translateY),
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.center,
              child: Opacity(
                opacity: opacity,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                    child: Row(
                      children: [
                        _FilterChip(
                          label: 'All',
                          count: allCount,
                          selected: selectedFilter == _ItemFilter.all,
                          onTap: () => onSelect(_ItemFilter.all),
                        ),
                        const SizedBox(width: 8),
                        _FilterChip(
                          label: 'Reminders',
                          count: remindersCount,
                          selected: selectedFilter == _ItemFilter.reminders,
                          onTap: () => onSelect(_ItemFilter.reminders),
                        ),
                        const SizedBox(width: 8),
                        _FilterChip(
                          label: 'Tasks',
                          count: tasksCount,
                          selected: selectedFilter == _ItemFilter.tasks,
                          onTap: () => onSelect(_ItemFilter.tasks),
                        ),
                        const SizedBox(width: 8),
                        _FilterChip(
                          label: 'Done',
                          count: doneCount,
                          selected: selectedFilter == _ItemFilter.completed,
                          onTap: () => onSelect(_ItemFilter.completed),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _RecedingFilterBarDelegate oldDelegate) {
    return oldDelegate.selectedFilter != selectedFilter ||
        oldDelegate.allCount != allCount ||
        oldDelegate.remindersCount != remindersCount ||
        oldDelegate.tasksCount != tasksCount ||
        oldDelegate.doneCount != doneCount;
  }
}

/// Minimalist obsidian-themed Floating Action Button matching Velora's aesthetic.
class _VeloraFab extends StatelessWidget {
  const _VeloraFab({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final bgColor = colors.dark ? colors.accentSurface : colors.accent;
    final iconColor = colors.dark ? colors.accent : Colors.white;

    return Semantics(
      button: true,
      label: 'New task or reminder',
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: bgColor,
          border: Border.all(
            color: colors.dark
                ? colors.accent.withValues(alpha: 0.36)
                : colors.accent,
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: colors.dark
                  ? Colors.black.withValues(alpha: 0.55)
                  : colors.accent.withValues(alpha: 0.28),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
            if (colors.dark)
              BoxShadow(
                color: colors.accent.withValues(alpha: 0.14),
                blurRadius: 16,
                spreadRadius: -2,
              ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onPressed,
            customBorder: const CircleBorder(),
            splashColor: colors.accent.withValues(alpha: 0.2),
            highlightColor: colors.accent.withValues(alpha: 0.1),
            child: Icon(Icons.add_rounded, size: 26, color: iconColor),
          ),
        ),
      ),
    );
  }
}

class _PermissionBanner extends StatelessWidget {
  const _PermissionBanner({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return PagePanel(
      selected: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          PageIcon(icon, selected: true),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: colors.label),
                const SizedBox(height: 2),
                Text(message, style: colors.supporting),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              foregroundColor: colors.accent,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(actionLabel),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return Material(
      color: selected ? colors.accent.withValues(alpha: 0.16) : colors.inset,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? colors.accent.withValues(alpha: 0.45)
                  : colors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: colors.caption.copyWith(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? colors.accent : colors.text,
                ),
              ),
              if (count > 0) ...[
                const SizedBox(width: 6),
                Text(
                  '$count',
                  style: colors.caption.copyWith(
                    fontSize: 11.5,
                    color: selected ? colors.accent : colors.muted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ReminderCard extends ConsumerWidget {
  const _ReminderCard({
    required this.reminder,
    required this.timeLabel,
  });

  final Reminder reminder;
  final String timeLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PageColors.of(context);
    final isDone = reminder.status == ReminderStatus.completed;
    final hasAlert = reminder.hasAlert;
    final isOverdue =
        !isDone && hasAlert && reminder.triggerAt.isBefore(DateTime.now());
    final repo = ref.read(reminderRepositoryProvider);

    final metaColor = isDone
        ? colors.muted
        : isOverdue
        ? AppColors.warning
        : hasAlert
        ? colors.accent
        : colors.muted;

    return PagePanel(
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => isDone
                ? repo.reopenReminder(reminder.id)
                : repo.completeReminder(reminder.id),
            borderRadius: BorderRadius.circular(999),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                isDone
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 22,
                color: isDone ? AppColors.success : colors.accent,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  reminder.title,
                  style: colors.label.copyWith(
                    fontSize: 15,
                    decoration: isDone ? TextDecoration.lineThrough : null,
                    color: isDone ? colors.muted : colors.text,
                  ),
                ),
                if (reminder.notes.trim().isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    reminder.notes.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: colors.supporting,
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _MetaChip(
                      icon: hasAlert
                          ? (isOverdue
                                ? Icons.schedule_rounded
                                : Icons.notifications_none_rounded)
                          : Icons.check_box_outlined,
                      label: isOverdue ? 'Overdue · $timeLabel' : timeLabel,
                      color: metaColor,
                      borderColor: metaColor.withValues(alpha: 0.28),
                      backgroundColor: metaColor.withValues(alpha: 0.10),
                    ),
                    if (hasAlert && reminder.repeatRule != ReminderRepeatRule.none)
                      _MetaChip(
                        icon: Icons.repeat_rounded,
                        label: reminder.repeatRule == ReminderRepeatRule.daily
                            ? 'Daily'
                            : 'Weekly',
                        color: colors.muted,
                        borderColor: colors.border,
                        backgroundColor: colors.inset,
                      ),
                    if (reminder.status == ReminderStatus.pendingPermission &&
                        hasAlert)
                      _MetaChip(
                        icon: Icons.lock_clock_outlined,
                        label: 'Needs permission',
                        color: AppColors.warning,
                        borderColor: AppColors.warning.withValues(alpha: 0.35),
                        backgroundColor:
                            AppColors.warning.withValues(alpha: 0.12),
                      ),
                  ],
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'More actions',
            padding: EdgeInsets.zero,
            icon: Icon(
              Icons.more_vert_rounded,
              size: 20,
              color: colors.muted,
            ),
            onSelected: (action) async {
              switch (action) {
                case 'snooze':
                  await repo.snoozeReminder(reminder.id);
                  if (context.mounted) {
                    AppSnackbar.showSuccess(
                      context,
                      'Snoozed "${reminder.title}" for 15 minutes.',
                    );
                  }
                  break;
                case 'toggle':
                  if (isDone) {
                    await repo.reopenReminder(reminder.id);
                  } else {
                    await repo.completeReminder(reminder.id);
                  }
                  break;
                case 'delete':
                  await repo.deleteReminder(reminder.id);
                  break;
              }
            },
            itemBuilder: (_) => [
              if (!isDone && hasAlert)
                const PopupMenuItem(
                  value: 'snooze',
                  child: Row(
                    children: [
                      Icon(Icons.snooze_rounded, size: 18),
                      SizedBox(width: 10),
                      Text('Snooze 15m'),
                    ],
                  ),
                ),
              PopupMenuItem(
                value: 'toggle',
                child: Row(
                  children: [
                    Icon(
                      isDone
                          ? Icons.replay_rounded
                          : Icons.check_circle_outline_rounded,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Text(isDone ? 'Reopen' : 'Mark done'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'delete',
                child: Row(
                  children: [
                    Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: colors.danger,
                    ),
                    const SizedBox(width: 10),
                    Text('Delete', style: TextStyle(color: colors.danger)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.borderColor,
    required this.backgroundColor,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color borderColor;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: colors.caption.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _CreateTaskReminderSheet extends ConsumerStatefulWidget {
  const _CreateTaskReminderSheet();

  @override
  ConsumerState<_CreateTaskReminderSheet> createState() =>
      _CreateTaskReminderSheetState();
}

class _CreateTaskReminderSheetState
    extends ConsumerState<_CreateTaskReminderSheet> {
  final _titleController = TextEditingController();
  final _notesController = TextEditingController();
  final _titleFocus = FocusNode();
  bool _withAlert = true;
  late DateTime _selectedDateTime;
  ReminderRepeatRule _repeatRule = ReminderRepeatRule.none;
  bool _saving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now().add(const Duration(minutes: 30));
    _selectedDateTime = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute,
    );
    _titleController.addListener(_onTitleChanged);
  }

  @override
  void dispose() {
    _titleController
      ..removeListener(_onTitleChanged)
      ..dispose();
    _notesController.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  void _onTitleChanged() {
    if (_errorText != null && _titleController.text.trim().isNotEmpty) {
      setState(() => _errorText = null);
    } else {
      setState(() {});
    }
  }

  ThemeData _pickerTheme(BuildContext context, PageColors colors) {
    final base = Theme.of(context);
    return base.copyWith(
      colorScheme: base.colorScheme.copyWith(
        primary: colors.accent,
        onPrimary: colors.dark ? const Color(0xFF0A0D16) : Colors.white,
        surface: colors.surface,
        onSurface: colors.text,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: colors.border),
        ),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: colors.inset,
        headerForegroundColor: colors.text,
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: colors.surface,
        dialBackgroundColor: colors.inset,
        hourMinuteColor: colors.inset,
        hourMinuteTextColor: colors.text,
        dayPeriodColor: colors.accentSurface,
        dayPeriodTextColor: colors.accent,
        dayPeriodBorderSide: BorderSide(color: colors.border),
        entryModeIconColor: colors.muted,
      ),
    );
  }

  Future<void> _pickDate() async {
    FocusScope.of(context).unfocus();
    final colors = PageColors.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final initial = _selectedDateTime.isBefore(today) ? today : _selectedDateTime;

    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365 * 3)),
      builder: (ctx, child) => Theme(
        data: _pickerTheme(ctx, colors),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (date == null || !mounted) return;
    setState(() {
      _selectedDateTime = DateTime(
        date.year,
        date.month,
        date.day,
        _selectedDateTime.hour,
        _selectedDateTime.minute,
      );
      _errorText = null;
    });
  }

  Future<void> _pickTime() async {
    FocusScope.of(context).unfocus();
    final colors = PageColors.of(context);
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_selectedDateTime),
      builder: (ctx, child) => Theme(
        data: _pickerTheme(ctx, colors),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (time == null || !mounted) return;
    setState(() {
      _selectedDateTime = DateTime(
        _selectedDateTime.year,
        _selectedDateTime.month,
        _selectedDateTime.day,
        time.hour,
        time.minute,
      );
      _errorText = null;
    });
  }

  void _applyQuickPreset(DateTime target) {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedDateTime = DateTime(
        target.year,
        target.month,
        target.day,
        target.hour,
        target.minute,
      );
      _errorText = null;
    });
  }

  String _formatDateOnly(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    final diff = target.difference(today).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Tomorrow';

    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final m = months[(dt.month - 1).clamp(0, 11)];
    final yr = dt.year == now.year ? '' : ', ${dt.year}';
    return '$m ${dt.day}$yr';
  }

  String _formatTimeOnly(DateTime dt) {
    final h12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final mm = dt.minute.toString().padLeft(2, '0');
    final amPm = dt.hour >= 12 ? 'PM' : 'AM';
    return '$h12:$mm $amPm';
  }

  Future<void> _save() async {
    if (_saving) return;
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      HapticFeedback.selectionClick();
      setState(() => _errorText = 'Enter a title for your task or reminder.');
      _titleFocus.requestFocus();
      return;
    }

    if (_withAlert && !_selectedDateTime.isAfter(DateTime.now())) {
      HapticFeedback.selectionClick();
      setState(() => _errorText = 'Choose a future time for a timed reminder.');
      return;
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });

    try {
      final outcome = await ref.read(reminderRepositoryProvider).createReminder(
        title: title,
        notes: _notesController.text.trim(),
        triggerAt: _withAlert ? _selectedDateTime : null,
        repeatRule: _withAlert ? _repeatRule : ReminderRepeatRule.none,
      );
      if (!mounted) return;
      Navigator.of(context).pop(outcome);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorText = 'Could not save: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final safeBottom = MediaQuery.of(context).padding.bottom;
    final hasTitle = _titleController.text.trim().isNotEmpty;

    final now = DateTime.now();
    final tonight = DateTime(now.year, now.month, now.day, 20, 0);
    final tomorrowMorning = DateTime(now.year, now.month, now.day + 1, 9, 0);

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(
          color: colors.border.withValues(alpha: 0.6),
          width: 1,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          (bottomInset > 0 ? bottomInset : safeBottom) + 18,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 34,
                  height: 3.5,
                  decoration: BoxDecoration(
                    color: colors.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Header row
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'New task or reminder',
                      style: colors.label.copyWith(fontSize: 16.5),
                    ),
                  ),
                  Material(
                    color: Colors.transparent,
                    shape: const CircleBorder(),
                    child: InkWell(
                      onTap: () => Navigator.of(context).pop(),
                      customBorder: const CircleBorder(),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.close_rounded,
                          size: 20,
                          color: colors.muted,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Unified borderless composer (zero focus border)
              Container(
                decoration: BoxDecoration(
                  color: colors.inset,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: colors.border.withValues(alpha: 0.5),
                  ),
                ),
                child: Column(
                  children: [
                    TextField(
                      controller: _titleController,
                      focusNode: _titleFocus,
                      autofocus: true,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.next,
                      cursorColor: colors.accent,
                      style: colors.body.copyWith(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w500,
                        color: colors.text,
                      ),
                      decoration: InputDecoration(
                        hintText: 'What needs to get done?',
                        hintStyle: colors.supporting.copyWith(fontSize: 15),
                        filled: false,
                        isDense: true,
                        contentPadding: const EdgeInsets.fromLTRB(
                          16,
                          15,
                          16,
                          13,
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        errorBorder: InputBorder.none,
                        focusedErrorBorder: InputBorder.none,
                      ),
                    ),
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: 16,
                      endIndent: 16,
                      color: colors.border.withValues(alpha: 0.45),
                    ),
                    TextField(
                      controller: _notesController,
                      minLines: 1,
                      maxLines: 3,
                      textCapitalization: TextCapitalization.sentences,
                      cursorColor: colors.accent,
                      style: colors.body.copyWith(
                        fontSize: 13.5,
                        color: colors.text.withValues(alpha: 0.9),
                      ),
                      decoration: InputDecoration(
                        hintText: 'Add notes (optional)',
                        hintStyle: colors.supporting.copyWith(
                          fontSize: 13.5,
                          color: colors.muted.withValues(alpha: 0.78),
                        ),
                        filled: false,
                        isDense: true,
                        contentPadding: const EdgeInsets.fromLTRB(
                          16,
                          12,
                          16,
                          14,
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        errorBorder: InputBorder.none,
                        focusedErrorBorder: InputBorder.none,
                      ),
                    ),
                  ],
                ),
              ),

              if (_errorText != null) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: 15,
                      color: colors.danger,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _errorText!,
                        style: colors.caption.copyWith(
                          color: colors.danger,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 14),

              // Minimalist timed-alert toggle row
              Material(
                color: colors.inset,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _withAlert = !_withAlert;
                      _errorText = null;
                    });
                  },
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: colors.border.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _withAlert
                              ? Icons.notifications_none_rounded
                              : Icons.check_circle_outline_rounded,
                          size: 19,
                          color: _withAlert ? colors.accent : colors.muted,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Remind me at a specific time',
                                style: colors.label.copyWith(fontSize: 14),
                              ),
                              const SizedBox(height: 1.5),
                              Text(
                                _withAlert
                                    ? 'Sends a notification alert when due'
                                    : 'Saved as a reference task with no alert',
                                style: colors.supporting.copyWith(fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        _MinimalToggle(value: _withAlert),
                      ],
                    ),
                  ),
                ),
              ),

              // Smoothly animated schedule controls
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: _withAlert
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: 12),

                          // Separate Date & Time tiles
                          Row(
                            children: [
                              Expanded(
                                child: _ScheduleFieldTile(
                                  icon: Icons.calendar_today_rounded,
                                  label: _formatDateOnly(_selectedDateTime),
                                  onTap: _pickDate,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _ScheduleFieldTile(
                                  icon: Icons.schedule_rounded,
                                  label: _formatTimeOnly(_selectedDateTime),
                                  onTap: _pickTime,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),

                          // Quick presets
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            child: Row(
                              children: [
                                _SheetPill(
                                  label: 'In 30m',
                                  selected: false,
                                  onTap: () => _applyQuickPreset(
                                    DateTime.now().add(
                                      const Duration(minutes: 30),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 7),
                                _SheetPill(
                                  label: 'In 1h',
                                  selected: false,
                                  onTap: () => _applyQuickPreset(
                                    DateTime.now().add(
                                      const Duration(hours: 1),
                                    ),
                                  ),
                                ),
                                if (tonight.isAfter(now)) ...[
                                  const SizedBox(width: 7),
                                  _SheetPill(
                                    label: 'Tonight 8 PM',
                                    selected: false,
                                    onTap: () => _applyQuickPreset(tonight),
                                  ),
                                ],
                                const SizedBox(width: 7),
                                _SheetPill(
                                  label: 'Tomorrow 9 AM',
                                  selected: false,
                                  onTap: () =>
                                      _applyQuickPreset(tomorrowMorning),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Repeat cadence pills (matches Velora filter pills)
                          Row(
                            children: [
                              Text(
                                'Repeat',
                                style: colors.caption.copyWith(
                                  fontSize: 12.5,
                                  color: colors.muted,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Wrap(
                                  spacing: 7,
                                  runSpacing: 7,
                                  children: [
                                    for (final rule
                                        in ReminderRepeatRule.values)
                                      _SheetPill(
                                        label: rule == ReminderRepeatRule.none
                                            ? 'Once'
                                            : rule == ReminderRepeatRule.daily
                                            ? 'Daily'
                                            : 'Weekly',
                                        selected: _repeatRule == rule,
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          setState(() => _repeatRule = rule);
                                        },
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      )
                    : const SizedBox.shrink(),
              ),

              const SizedBox(height: 18),

              // Clean Velora-themed primary button
              Material(
                color: hasTitle
                    ? (colors.dark ? colors.accentSurface : colors.accent)
                    : colors.inset,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  onTap: _saving ? null : _save,
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: hasTitle
                            ? (colors.dark
                                  ? colors.accent.withValues(alpha: 0.42)
                                  : colors.accent)
                            : colors.border.withValues(alpha: 0.5),
                      ),
                    ),
                    child: _saving
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colors.dark ? colors.accent : Colors.white,
                            ),
                          )
                        : Text(
                            _withAlert ? 'Save reminder' : 'Save task',
                            style: colors.label.copyWith(
                              fontSize: 14.5,
                              color: hasTitle
                                  ? (colors.dark ? colors.accent : Colors.white)
                                  : colors.muted.withValues(alpha: 0.65),
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MinimalToggle extends StatelessWidget {
  const _MinimalToggle({required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      width: 42,
      height: 24,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: value
            ? colors.accent.withValues(alpha: colors.dark ? 0.28 : 0.2)
            : colors.surface,
        border: Border.all(
          color: value
              ? colors.accent.withValues(alpha: 0.55)
              : colors.border,
        ),
      ),
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: value ? colors.accent : colors.muted.withValues(alpha: 0.7),
          ),
        ),
      ),
    );
  }
}

class _ScheduleFieldTile extends StatelessWidget {
  const _ScheduleFieldTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return Material(
      color: colors.inset,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: colors.border.withValues(alpha: 0.55),
            ),
          ),
          child: Row(
            children: [
              Icon(icon, size: 16, color: colors.accent),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: colors.caption.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.text,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetPill extends StatelessWidget {
  const _SheetPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return Material(
      color: selected ? colors.accent.withValues(alpha: 0.16) : colors.inset,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6.5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? colors.accent.withValues(alpha: 0.45)
                  : colors.border.withValues(alpha: 0.65),
            ),
          ),
          child: Text(
            label,
            style: colors.caption.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: selected ? colors.accent : colors.muted,
            ),
          ),
        ),
      ),
    );
  }
}
