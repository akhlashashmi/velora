import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../agent/agent_providers.dart';
import '../data/database.dart';
import '../theme/app_colors.dart';
import '../widgets/app_page.dart';

/// Displays scheduled, pending-permission, and completed reminders.
class RemindersScreen extends ConsumerWidget {
  const RemindersScreen({super.key});

  String _formatDateTime(DateTime dt) {
    final local = dt.toLocal();
    final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final mm = local.minute.toString().padLeft(2, '0');
    final amPm = local.hour >= 12 ? 'PM' : 'AM';
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    return '${local.year}-$month-$day · $hour12:$mm $amPm';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PageColors.of(context);
    final remindersAsync = ref.watch(remindersStreamProvider);

    return AppPage(
      title: 'Reminders',
      actions: [
        PageIconButton(
          icon: Icons.tune_rounded,
          tooltip: 'Tools & permissions',
          onPressed: () => context.push('/settings/tools'),
        ),
      ],
      body: remindersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: AppPage.contentPadding,
            child: PageMessage(
              icon: Icons.error_outline_rounded,
              title: 'Could not load reminders',
              message: '$err',
            ),
          ),
        ),
        data: (items) {
          if (items.isEmpty) {
            return Center(
              child: Padding(
                padding: AppPage.contentPadding,
                child: const PageMessage(
                  icon: Icons.notifications_active_outlined,
                  title: 'No reminders yet',
                  message:
                      'Ask Velora to remind you about something—like "Remind me at 11 AM tomorrow to pay the bill."',
                ),
              ),
            );
          }

          final pendingPerm = items
              .where((r) => r.status == ReminderStatus.pendingPermission)
              .toList();
          final upcoming = items
              .where((r) => r.status == ReminderStatus.scheduled)
              .toList();
          final completed = items
              .where((r) => r.status == ReminderStatus.completed)
              .toList();

          return ListView(
            padding: AppPage.contentPadding,
            children: [
              if (pendingPerm.isNotEmpty) ...[
                PagePanel(
                  selected: true,
                  child: Row(
                    children: [
                      const PageIcon(Icons.alarm_off_rounded, selected: true),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Exact alarm permission needed',
                              style: colors.label,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Grant Alarms & reminders access so pending reminders ring on time.',
                              style: colors.supporting,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () async {
                          await ref
                              .read(permissionCoordinatorProvider)
                              .requestExactAlarmPermission();
                          await ref
                              .read(reminderRepositoryProvider)
                              .activatePendingPermissionReminders();
                        },
                        child: const Text('Allow'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const PageSectionLabel('Waiting for permission'),
                for (final r in pendingPerm) ...[
                  _ReminderCard(
                    reminder: r,
                    subtitle: _formatDateTime(r.triggerAt),
                  ),
                  const SizedBox(height: 8),
                ],
                const SizedBox(height: 12),
              ],
              if (upcoming.isNotEmpty) ...[
                const PageSectionLabel('Upcoming'),
                for (final r in upcoming) ...[
                  _ReminderCard(
                    reminder: r,
                    subtitle: _formatDateTime(r.triggerAt),
                  ),
                  const SizedBox(height: 8),
                ],
                const SizedBox(height: 12),
              ],
              if (completed.isNotEmpty) ...[
                const PageSectionLabel('Completed'),
                for (final r in completed) ...[
                  _ReminderCard(
                    reminder: r,
                    subtitle: _formatDateTime(r.triggerAt),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ],
          );
        },
      ),
    );
  }
}

class _ReminderCard extends ConsumerWidget {
  const _ReminderCard({
    required this.reminder,
    required this.subtitle,
  });

  final Reminder reminder;
  final String subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PageColors.of(context);
    final isDone = reminder.status == ReminderStatus.completed;
    final repo = ref.read(reminderRepositoryProvider);

    return PagePanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          IconButton(
            tooltip: isDone ? 'Completed' : 'Mark complete',
            icon: Icon(
              isDone
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: isDone ? AppColors.success : colors.accent,
            ),
            onPressed: isDone ? null : () => repo.completeReminder(reminder.id),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  reminder.title,
                  style: colors.label.copyWith(
                    decoration: isDone ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  reminder.repeatRule == ReminderRepeatRule.none
                      ? subtitle
                      : '$subtitle · ${reminder.repeatRule.name}',
                  style: colors.supporting,
                ),
              ],
            ),
          ),
          if (!isDone)
            IconButton(
              tooltip: 'Snooze 15m',
              icon: Icon(Icons.snooze_rounded, size: 20, color: colors.muted),
              onPressed: () => repo.snoozeReminder(reminder.id),
            ),
          IconButton(
            tooltip: 'Delete reminder',
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 20,
              color: colors.danger,
            ),
            onPressed: () => repo.deleteReminder(reminder.id),
          ),
        ],
      ),
    );
  }
}
