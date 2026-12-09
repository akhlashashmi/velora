import '../../data/database.dart';
import '../../data/reminder_repository.dart';
import '../core/agent_tool.dart';

String _formatReminderTime(DateTime dt) {
  final local = dt.toLocal();
  final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final mm = local.minute.toString().padLeft(2, '0');
  final amPm = local.hour >= 12 ? 'PM' : 'AM';
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  return '${local.year}-$month-$day $hour12:$mm $amPm';
}

ReminderRepeatRule _parseRepeatRule(String? raw) {
  switch (raw) {
    case 'daily':
      return ReminderRepeatRule.daily;
    case 'weekly':
      return ReminderRepeatRule.weekly;
    default:
      return ReminderRepeatRule.none;
  }
}

Map<String, dynamic> _reminderJson(Reminder r) => {
      'id': r.id,
      'title': r.title,
      'notes': r.notes,
      'triggerAtIso': r.triggerAt.toLocal().toIso8601String(),
      'formattedTime': _formatReminderTime(r.triggerAt),
      'repeatRule': r.repeatRule.name,
      'status': r.status.name,
    };

DateTime? _parseTriggerIso(String raw) {
  final parsed = DateTime.tryParse(raw.trim());
  return parsed?.toLocal();
}

/// Schedules an exact notification reminder persisted in Drift + Android AlarmManager.
class CreateReminderTool extends AgentTool {
  CreateReminderTool(this._repo);

  final ReminderRepository _repo;

  @override
  String get name => 'create_reminder';

  @override
  String get displayName => 'Create Reminder';

  @override
  String get category => 'productivity';

  @override
  String get description =>
      'Creates and schedules a reminder notification at a specific local date and time (e.g., tomorrow at 11:00 AM to pay a bill). '
      'Always resolve the target ISO-8601 timestamp accurately using get_current_datetime first if relative time was given.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.localMutation;

  @override
  List<ToolPermission> get requiredPermissions => const [
        ToolPermission.notifications,
        ToolPermission.exactAlarms,
      ];

  @override
  Map<String, ToolParamSpec> get parameters => const {
        'title': ToolParamSpec(
          type: 'string',
          required: true,
          description: 'Clear reminder title, e.g. "Pay the electricity bill".',
        ),
        'triggerAtIso': ToolParamSpec(
          type: 'string',
          required: true,
          description:
              'Future local date-time in ISO-8601 format, e.g. "2026-12-09T11:00:00".',
        ),
        'notes': ToolParamSpec(
          type: 'string',
          required: false,
          description: 'Optional extra details for the reminder notification.',
        ),
        'repeatRule': ToolParamSpec(
          type: 'string',
          required: false,
          enumValues: ['none', 'daily', 'weekly'],
          description: 'Optional recurrence interval: none, daily, or weekly.',
        ),
      };

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final title = invocation.args['title'] as String;
    final rawIso = invocation.args['triggerAtIso'] as String;
    final notes = (invocation.args['notes'] as String?) ?? '';
    final repeatRule = _parseRepeatRule(invocation.args['repeatRule'] as String?);

    final triggerAt = _parseTriggerIso(rawIso);
    if (triggerAt == null) {
      return ToolResult.error(
        errorCode: 'INVALID_TIMESTAMP',
        retryable: true,
        message: 'Could not parse "$rawIso" as an ISO-8601 date-time.',
        hint: 'Pass local ISO-8601 format like YYYY-MM-DDTHH:MM:SS.',
      );
    }

    final now = context.now().toLocal();
    if (!triggerAt.isAfter(now)) {
      return ToolResult.error(
        errorCode: 'PAST_TIMESTAMP',
        retryable: true,
        message:
            'The time ${_formatReminderTime(triggerAt)} is already in the past (current time is ${_formatReminderTime(now)}).',
        hint: 'Calculate the upcoming future timestamp and call create_reminder again.',
      );
    }

    if (context.cancellationToken.isCancelled) {
      return ToolResult.error(
        errorCode: 'CANCELLED',
        message: 'Reminder creation was cancelled.',
      );
    }

    final outcome = await _repo.createReminder(
      title: title,
      triggerAt: triggerAt,
      notes: notes,
      repeatRule: repeatRule,
      conversationId: context.conversationId,
      now: now,
    );

    if (outcome.permissionError != null) {
      final err = outcome.permissionError!;
      return ToolResult.error(
        errorCode: err.errorCode ?? 'PERMISSION_REQUIRED',
        requiredActionType: err.requiredActionType,
        requiredActionLabel: err.requiredActionLabel,
        message:
            'Saved reminder "$title" for ${_formatReminderTime(triggerAt)}, pending permission: ${err.userMessage}',
        data: {
          'reminder': _reminderJson(outcome.reminder),
          'savedPendingPermission': true,
        },
        uiCardTitle: 'Permission needed: $title',
        uiCardSubtitle: _formatReminderTime(triggerAt),
      );
    }

    return ToolResult.success(
      data: {'reminder': _reminderJson(outcome.reminder)},
      userMessage:
          'Reminder "$title" scheduled for ${_formatReminderTime(triggerAt)}.',
      uiCardTitle: title,
      uiCardSubtitle: 'Reminder · ${_formatReminderTime(triggerAt)}',
    );
  }
}

/// Lists saved reminders from local storage.
class ListRemindersTool extends AgentTool {
  ListRemindersTool(this._repo);

  final ReminderRepository _repo;

  @override
  String get name => 'list_reminders';

  @override
  String get displayName => 'List Reminders';

  @override
  String get category => 'productivity';

  @override
  String get description =>
      'Lists saved reminders ordered by time so you can read, verify, update, complete, or delete them.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.readOnly;

  @override
  Map<String, ToolParamSpec> get parameters => const {
        'includeCompleted': ToolParamSpec(
          type: 'boolean',
          required: false,
          description: 'If true, includes completed reminders as well.',
        ),
      };

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final includeCompleted =
        (invocation.args['includeCompleted'] as bool?) ?? false;
    final items = await _repo.listReminders(includeCompleted: includeCompleted);

    return ToolResult.success(
      data: {
        'count': items.length,
        'reminders': [for (final r in items) _reminderJson(r)],
      },
      userMessage: items.isEmpty
          ? 'No active reminders found.'
          : 'Found ${items.length} reminder(s).',
      uiCardTitle: 'Reminders',
      uiCardSubtitle: '${items.length} reminder(s)',
    );
  }
}

/// Updates an existing reminder's title, time, notes, or recurrence.
class UpdateReminderTool extends AgentTool {
  UpdateReminderTool(this._repo);

  final ReminderRepository _repo;

  @override
  String get name => 'update_reminder';

  @override
  String get displayName => 'Update Reminder';

  @override
  String get category => 'productivity';

  @override
  String get description =>
      'Updates an existing reminder\'s time, title, notes, or repeat rule by ID. '
      'Call list_reminders first if you do not have the reminder ID.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.localMutation;

  @override
  List<ToolPermission> get requiredPermissions => const [
        ToolPermission.notifications,
        ToolPermission.exactAlarms,
      ];

  @override
  Map<String, ToolParamSpec> get parameters => const {
        'id': ToolParamSpec(
          type: 'integer',
          required: true,
          minInt: 1,
          description: 'Numeric ID of the reminder to update.',
        ),
        'title': ToolParamSpec(
          type: 'string',
          required: false,
          description: 'Updated title.',
        ),
        'triggerAtIso': ToolParamSpec(
          type: 'string',
          required: false,
          description: 'Updated future ISO-8601 date-time.',
        ),
        'notes': ToolParamSpec(
          type: 'string',
          required: false,
          description: 'Updated notes.',
        ),
        'repeatRule': ToolParamSpec(
          type: 'string',
          required: false,
          enumValues: ['none', 'daily', 'weekly'],
          description: 'Updated repeat rule.',
        ),
      };

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final id = invocation.args['id'] as int;
    final rawIso = invocation.args['triggerAtIso'] as String?;
    DateTime? nextTrigger;
    final now = context.now().toLocal();
    if (rawIso != null) {
      nextTrigger = _parseTriggerIso(rawIso);
      if (nextTrigger == null) {
        return ToolResult.error(
          errorCode: 'INVALID_TIMESTAMP',
          retryable: true,
          message: 'Could not parse "$rawIso" as an ISO-8601 date-time.',
        );
      }
      if (!nextTrigger.isAfter(now)) {
        return ToolResult.error(
          errorCode: 'PAST_TIMESTAMP',
          retryable: true,
          message: 'Updated trigger time must be in the future.',
        );
      }
    }

    final outcome = await _repo.updateReminder(
      id: id,
      title: invocation.args['title'] as String?,
      notes: invocation.args['notes'] as String?,
      triggerAt: nextTrigger,
      repeatRule: invocation.args['repeatRule'] != null
          ? _parseRepeatRule(invocation.args['repeatRule'] as String?)
          : null,
      now: now,
    );

    if (outcome == null) {
      return ToolResult.error(
        errorCode: 'NOT_FOUND',
        message: 'No reminder exists with ID $id.',
      );
    }

    if (outcome.permissionError != null) {
      final err = outcome.permissionError!;
      return ToolResult.error(
        errorCode: err.errorCode ?? 'PERMISSION_REQUIRED',
        requiredActionType: err.requiredActionType,
        requiredActionLabel: err.requiredActionLabel,
        message:
            'Updated reminder "${outcome.reminder.title}", pending permission: ${err.userMessage}',
        data: {'reminder': _reminderJson(outcome.reminder)},
        uiCardTitle: 'Permission needed: ${outcome.reminder.title}',
        uiCardSubtitle: _formatReminderTime(outcome.reminder.triggerAt),
      );
    }

    return ToolResult.success(
      data: {'reminder': _reminderJson(outcome.reminder)},
      userMessage:
          'Updated reminder "${outcome.reminder.title}" for ${_formatReminderTime(outcome.reminder.triggerAt)}.',
      uiCardTitle: 'Updated · ${outcome.reminder.title}',
      uiCardSubtitle: _formatReminderTime(outcome.reminder.triggerAt),
    );
  }
}

/// Marks a reminder as completed and cancels its OS alarm.
class CompleteReminderTool extends AgentTool {
  CompleteReminderTool(this._repo);

  final ReminderRepository _repo;

  @override
  String get name => 'complete_reminder';

  @override
  String get displayName => 'Complete Reminder';

  @override
  String get category => 'productivity';

  @override
  String get description =>
      'Marks a reminder complete by ID and cancels any pending alarm.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.localMutation;

  @override
  Map<String, ToolParamSpec> get parameters => const {
        'id': ToolParamSpec(
          type: 'integer',
          required: true,
          minInt: 1,
          description: 'Numeric ID of the reminder to mark complete.',
        ),
      };

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final id = invocation.args['id'] as int;
    final completed = await _repo.completeReminder(id, now: context.now());
    if (completed == null) {
      return ToolResult.error(
        errorCode: 'NOT_FOUND',
        message: 'No reminder exists with ID $id.',
      );
    }
    return ToolResult.success(
      data: {'reminder': _reminderJson(completed)},
      userMessage: 'Marked "${completed.title}" as completed.',
      uiCardTitle: 'Completed · ${completed.title}',
    );
  }
}

/// Deletes a reminder permanently and cancels its OS alarm.
class DeleteReminderTool extends AgentTool {
  DeleteReminderTool(this._repo);

  final ReminderRepository _repo;

  @override
  String get name => 'delete_reminder';

  @override
  String get displayName => 'Delete Reminder';

  @override
  String get category => 'productivity';

  @override
  String get description =>
      'Deletes a reminder by ID and cancels any scheduled alarm notification.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.localMutation;

  @override
  Map<String, ToolParamSpec> get parameters => const {
        'id': ToolParamSpec(
          type: 'integer',
          required: true,
          minInt: 1,
          description: 'Numeric ID of the reminder to delete.',
        ),
      };

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final id = invocation.args['id'] as int;
    final deleted = await _repo.deleteReminder(id);
    if (!deleted) {
      return ToolResult.error(
        errorCode: 'NOT_FOUND',
        message: 'No reminder exists with ID $id.',
      );
    }
    return ToolResult.success(
      data: {'deletedId': id},
      userMessage: 'Reminder deleted.',
      uiCardTitle: 'Deleted reminder #$id',
    );
  }
}
