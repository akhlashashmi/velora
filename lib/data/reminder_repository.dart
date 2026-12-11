import 'package:drift/drift.dart';

import '../agent/core/agent_tool.dart';
import '../agent/core/permission_coordinator.dart';
import 'database.dart';

/// Sentinel timestamp stored for reference-only tasks (no scheduled alert)
/// so unified Tasks + Reminders work cleanly without requiring a DB schema migration.
final DateTime kNoAlertTriggerSentinel = DateTime.utc(9999, 12, 31, 23, 59);

extension ReminderTaskExtension on Reminder {
  /// `true` when this item has a scheduled notification time.
  bool get hasAlert => triggerAt.year < 9999;

  /// `true` when this item is a reference-only task without a notification alert.
  bool get isTaskOnly => !hasAlert;
}

class ReminderCreateOutcome {
  final Reminder reminder;
  final ToolResult? permissionError;
  final bool deduplicated;

  const ReminderCreateOutcome({
    required this.reminder,
    this.permissionError,
    this.deduplicated = false,
  });

  bool get scheduledExact => permissionError == null;
}

/// Manages local tasks and timed reminders in Drift and synchronizes OS exact alarms.
class ReminderRepository {
  ReminderRepository(this._db, this._bridge, this._permissions);

  final AppDatabase _db;
  final NativeToolBridge _bridge;
  final PermissionCoordinator _permissions;

  Stream<List<Reminder>> watchReminders() {
    return (_db.select(_db.reminders)..orderBy([
          (r) => OrderingTerm(expression: r.status),
          (r) => OrderingTerm(expression: r.triggerAt),
        ]))
        .watch();
  }

  Future<List<Reminder>> listReminders({bool includeCompleted = false}) {
    final query = _db.select(_db.reminders);
    if (!includeCompleted) {
      query.where((r) => r.status.isNotValue(ReminderStatus.completed.index));
    }
    query.orderBy([(r) => OrderingTerm(expression: r.triggerAt)]);
    return query.get();
  }

  Future<Reminder?> getById(int id) {
    return (_db.select(_db.reminders)..where((r) => r.id.equals(id)))
        .getSingleOrNull();
  }

  /// Creates either a timed reminder (when [triggerAt] is non-null) or a
  /// reference-only task (when [triggerAt] is null, requiring no alarm permissions).
  ///
  /// Idempotent against accidental duplicate submissions: if an active
  /// (non-completed) item with the same normalized title and matching trigger
  /// time (within 60 seconds, or both task-only) already exists, returns the
  /// existing record cleanly instead of inserting a duplicate.
  Future<ReminderCreateOutcome> createReminder({
    required String title,
    DateTime? triggerAt,
    String notes = '',
    ReminderRepeatRule repeatRule = ReminderRepeatRule.none,
    int? conversationId,
    DateTime? now,
  }) async {
    final ts = now ?? DateTime.now();
    final trimmedTitle = title.trim();
    final normalizedTitle = trimmedTitle.toLowerCase();
    final isTaskOnly = triggerAt == null;

    // Semantic idempotency check against active reminders/tasks.
    final activeItems = await listReminders(includeCompleted: false);
    for (final existing in activeItems) {
      if (existing.title.trim().toLowerCase() != normalizedTitle) continue;
      if (isTaskOnly && existing.isTaskOnly) {
        return ReminderCreateOutcome(reminder: existing, deduplicated: true);
      }
      if (!isTaskOnly &&
          existing.hasAlert &&
          existing.triggerAt.difference(triggerAt).abs() <=
              const Duration(minutes: 1)) {
        final permError = await _permissions.checkPermissions([
          ToolPermission.notifications,
          ToolPermission.exactAlarms,
        ]);
        if (permError == null) {
          await _armNativeAlarm(existing);
        }
        return ReminderCreateOutcome(
          reminder: existing,
          permissionError: permError,
          deduplicated: true,
        );
      }
    }

    if (isTaskOnly) {
      final id = await _db.into(_db.reminders).insert(
            RemindersCompanion.insert(
              title: trimmedTitle,
              notes: Value(notes),
              triggerAt: kNoAlertTriggerSentinel,
              repeatRule: const Value(ReminderRepeatRule.none),
              status: const Value(ReminderStatus.scheduled),
              createdAt: ts,
              updatedAt: ts,
              conversationId: Value(conversationId),
            ),
          );
      final created = (await getById(id))!;
      return ReminderCreateOutcome(reminder: created);
    }

    final permError = await _permissions.checkPermissions([
      ToolPermission.notifications,
      ToolPermission.exactAlarms,
    ]);

    final status = permError == null
        ? ReminderStatus.scheduled
        : ReminderStatus.pendingPermission;

    final id = await _db.into(_db.reminders).insert(
          RemindersCompanion.insert(
            title: trimmedTitle,
            notes: Value(notes),
            triggerAt: triggerAt,
            repeatRule: Value(repeatRule),
            status: Value(status),
            createdAt: ts,
            updatedAt: ts,
            conversationId: Value(conversationId),
          ),
        );

    final created = (await getById(id))!;
    if (permError != null) {
      // If notifications are granted but exact alarms are not, still arm the
      // Android Tier-2 inexact fallback alarm so the reminder can still fire.
      if (permError.errorCode == 'EXACT_ALARM_PERMISSION_REQUIRED') {
        await _armNativeAlarm(created);
      }
      return ReminderCreateOutcome(reminder: created, permissionError: permError);
    }

    final armed = await _armNativeAlarm(created);
    if (!armed) {
      await _setStatus(id, ReminderStatus.pendingPermission, ts);
      final updated = (await getById(id))!;
      return ReminderCreateOutcome(
        reminder: updated,
        permissionError: ToolResult.error(
          errorCode: 'EXACT_ALARM_PERMISSION_REQUIRED',
          requiredActionType: 'exactAlarmPermission',
          requiredActionLabel: 'Allow exact alarms',
          message:
              'Reminder "$trimmedTitle" was saved, but exact alarm permission is needed to ring at the scheduled time.',
        ),
      );
    }

    return ReminderCreateOutcome(reminder: created);
  }

  Future<ReminderCreateOutcome?> updateReminder({
    required int id,
    String? title,
    String? notes,
    DateTime? triggerAt,
    bool clearAlert = false,
    ReminderRepeatRule? repeatRule,
    DateTime? now,
  }) async {
    final existing = await getById(id);
    if (existing == null) return null;

    final ts = now ?? DateTime.now();
    final nextTitle = title ?? existing.title;
    final nextNotes = notes ?? existing.notes;
    final nextTrigger = clearAlert
        ? kNoAlertTriggerSentinel
        : (triggerAt ?? existing.triggerAt);
    final nextHasAlert = nextTrigger.year < 9999;
    final nextRepeat = nextHasAlert
        ? (repeatRule ?? existing.repeatRule)
        : ReminderRepeatRule.none;

    if (!nextHasAlert) {
      await (_db.update(_db.reminders)..where((r) => r.id.equals(id))).write(
        RemindersCompanion(
          title: Value(nextTitle),
          notes: Value(nextNotes),
          triggerAt: Value(kNoAlertTriggerSentinel),
          repeatRule: const Value(ReminderRepeatRule.none),
          status: const Value(ReminderStatus.scheduled),
          updatedAt: Value(ts),
        ),
      );
      await _bridge.cancelReminderAlarm(id);
      final updated = (await getById(id))!;
      return ReminderCreateOutcome(reminder: updated);
    }

    final permError = await _permissions.checkPermissions([
      ToolPermission.notifications,
      ToolPermission.exactAlarms,
    ]);
    final nextStatus = permError == null
        ? ReminderStatus.scheduled
        : ReminderStatus.pendingPermission;

    await (_db.update(_db.reminders)..where((r) => r.id.equals(id))).write(
      RemindersCompanion(
        title: Value(nextTitle),
        notes: Value(nextNotes),
        triggerAt: Value(nextTrigger),
        repeatRule: Value(nextRepeat),
        status: Value(nextStatus),
        updatedAt: Value(ts),
      ),
    );

    final updated = (await getById(id))!;
    if (permError != null) {
      if (permError.errorCode == 'EXACT_ALARM_PERMISSION_REQUIRED') {
        await _armNativeAlarm(updated);
      }
      return ReminderCreateOutcome(reminder: updated, permissionError: permError);
    }

    await _armNativeAlarm(updated);
    return ReminderCreateOutcome(reminder: updated);
  }

  Future<Reminder?> completeReminder(int id, {DateTime? now}) async {
    final existing = await getById(id);
    if (existing == null) return null;
    await _setStatus(id, ReminderStatus.completed, now ?? DateTime.now());
    await _bridge.cancelReminderAlarm(id);
    return getById(id);
  }

  Future<Reminder?> reopenReminder(int id, {DateTime? now}) async {
    final existing = await getById(id);
    if (existing == null) return null;
    final ts = now ?? DateTime.now();
    await _setStatus(id, ReminderStatus.scheduled, ts);
    final updated = await getById(id);
    if (updated != null && updated.hasAlert && updated.triggerAt.isAfter(ts)) {
      await _armNativeAlarm(updated);
    }
    return updated;
  }

  Future<ReminderCreateOutcome?> snoozeReminder(
    int id, {
    Duration by = const Duration(minutes: 15),
    DateTime? now,
  }) {
    final ts = now ?? DateTime.now();
    return updateReminder(
      id: id,
      triggerAt: ts.add(by),
      now: ts,
    );
  }

  Future<bool> deleteReminder(int id) async {
    final deleted =
        await (_db.delete(_db.reminders)..where((r) => r.id.equals(id))).go();
    if (deleted > 0) {
      await _bridge.cancelReminderAlarm(id);
      return true;
    }
    return false;
  }

  /// Reconciles background reminder events that fired while Flutter was closed,
  /// activates any pending-permission reminders, and re-syncs OS alarms.
  Future<void> reconcileWithNativeStorage({DateTime? now}) async {
    final pendingEvents = await _bridge.drainPendingReminderEvents();
    for (final ev in pendingEvents) {
      final id = (ev['id'] as num?)?.toInt();
      final event = ev['event'] as String?;
      final rawMillis = (ev['triggerAtMillis'] as num?)?.toInt();
      if (id != null && event != null) {
        await handleNativeReminderEvent(
          id,
          event,
          rawMillis == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(rawMillis),
        );
      }
    }
    await activatePendingPermissionReminders(now: now);
    await syncAllScheduledAlarms();
  }

  /// Arms any reminders that were waiting for Notifications / Exact Alarms permission.
  Future<int> activatePendingPermissionReminders({DateTime? now}) async {
    final permError = await _permissions.checkPermissions([
      ToolPermission.notifications,
      ToolPermission.exactAlarms,
    ]);
    if (permError != null) return 0;

    final ts = now ?? DateTime.now();
    final pending = await (_db.select(_db.reminders)
          ..where(
            (r) => r.status.equals(ReminderStatus.pendingPermission.index),
          ))
        .get();

    var activated = 0;
    for (final item in pending) {
      if (item.isTaskOnly) {
        await _setStatus(item.id, ReminderStatus.scheduled, ts);
        continue;
      }
      if (item.triggerAt.isBefore(ts) &&
          item.repeatRule == ReminderRepeatRule.none) {
        await _setStatus(item.id, ReminderStatus.completed, ts);
        continue;
      }
      final nextTime = item.triggerAt.isBefore(ts)
          ? _advanceRecurring(item.triggerAt, item.repeatRule, ts)
          : item.triggerAt;
      await (_db.update(_db.reminders)..where((r) => r.id.equals(item.id)))
          .write(
        RemindersCompanion(
          triggerAt: Value(nextTime),
          status: const Value(ReminderStatus.scheduled),
          updatedAt: Value(ts),
        ),
      );
      final updated = await getById(item.id);
      if (updated != null && await _armNativeAlarm(updated)) {
        activated++;
      }
    }
    return activated;
  }

  Future<void> syncAllScheduledAlarms() async {
    final active = await (_db.select(_db.reminders)
          ..where((r) => r.status.isNotValue(ReminderStatus.completed.index)))
        .get();
    await _bridge.syncScheduledReminders([
      for (final item in active)
        if (item.hasAlert)
          {
            'id': item.id,
            'title': item.title,
            'notes': item.notes,
            'triggerAtMillis': item.triggerAt.millisecondsSinceEpoch,
            'repeatRule': item.repeatRule.name,
          },
    ]);
  }

  Future<void> handleNativeReminderEvent(
    int id,
    String event,
    DateTime? newTriggerAt,
  ) async {
    final ts = DateTime.now();
    switch (event) {
      case 'fired':
      case 'completed':
        await _setStatus(id, ReminderStatus.completed, ts);
        break;
      case 'snoozed':
      case 'rescheduled':
        if (newTriggerAt != null) {
          await (_db.update(_db.reminders)..where((r) => r.id.equals(id)))
              .write(
            RemindersCompanion(
              triggerAt: Value(newTriggerAt),
              status: const Value(ReminderStatus.scheduled),
              updatedAt: Value(ts),
            ),
          );
        }
        break;
    }
  }

  Future<bool> _armNativeAlarm(Reminder item) {
    if (item.isTaskOnly) return Future.value(true);
    return _bridge.scheduleReminderAlarm(
      reminderId: item.id,
      title: item.title,
      notes: item.notes,
      triggerAtMillis: item.triggerAt.millisecondsSinceEpoch,
      repeatRule: item.repeatRule.name,
    );
  }

  Future<void> _setStatus(int id, ReminderStatus status, DateTime ts) async {
    await (_db.update(_db.reminders)..where((r) => r.id.equals(id))).write(
      RemindersCompanion(
        status: Value(status),
        updatedAt: Value(ts),
      ),
    );
  }

  DateTime _advanceRecurring(
    DateTime from,
    ReminderRepeatRule rule,
    DateTime now,
  ) {
    var cursor = from;
    final step = rule == ReminderRepeatRule.weekly
        ? const Duration(days: 7)
        : const Duration(days: 1);
    while (!cursor.isAfter(now)) {
      cursor = cursor.add(step);
    }
    return cursor;
  }
}
