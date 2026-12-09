import 'package:drift/drift.dart';

import '../agent/core/agent_tool.dart';
import '../agent/core/permission_coordinator.dart';
import 'database.dart';

class ReminderCreateOutcome {
  final Reminder reminder;
  final ToolResult? permissionError;

  const ReminderCreateOutcome({
    required this.reminder,
    this.permissionError,
  });

  bool get scheduledExact => permissionError == null;
}

/// Manages local reminders in Drift and synchronizes OS exact alarms.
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

  Future<ReminderCreateOutcome> createReminder({
    required String title,
    required DateTime triggerAt,
    String notes = '',
    ReminderRepeatRule repeatRule = ReminderRepeatRule.none,
    int? conversationId,
    DateTime? now,
  }) async {
    final ts = now ?? DateTime.now();
    final permError = await _permissions.checkPermissions([
      ToolPermission.notifications,
      ToolPermission.exactAlarms,
    ]);

    final status = permError == null
        ? ReminderStatus.scheduled
        : ReminderStatus.pendingPermission;

    final id = await _db.into(_db.reminders).insert(
          RemindersCompanion.insert(
            title: title,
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
              'Reminder "$title" was saved, but exact alarm permission is needed to ring at the scheduled time.',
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
    ReminderRepeatRule? repeatRule,
    DateTime? now,
  }) async {
    final existing = await getById(id);
    if (existing == null) return null;

    final ts = now ?? DateTime.now();
    final nextTitle = title ?? existing.title;
    final nextNotes = notes ?? existing.notes;
    final nextTrigger = triggerAt ?? existing.triggerAt;
    final nextRepeat = repeatRule ?? existing.repeatRule;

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
          ..where((r) => r.status.equals(ReminderStatus.scheduled.index)))
        .get();
    await _bridge.syncScheduledReminders([
      for (final item in active)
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
