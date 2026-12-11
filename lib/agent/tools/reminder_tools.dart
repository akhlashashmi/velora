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
      'kind': r.hasAlert ? 'reminder' : 'task',
      'hasAlert': r.hasAlert,
      if (r.hasAlert) 'triggerAtIso': r.triggerAt.toLocal().toIso8601String(),
      'formattedTime':
          r.hasAlert ? _formatReminderTime(r.triggerAt) : 'No alert (task)',
      'repeatRule': r.repeatRule.name,
      'status': r.status.name,
    };

DateTime? _parseTriggerIso(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final parsed = DateTime.tryParse(raw.trim());
  return parsed?.toLocal();
}

/// Creates either a timed reminder (with OS notification) or a reference-only
/// task (no notification) in Velora's unified Tasks & Reminders list.
class CreateReminderTool extends AgentTool {
  CreateReminderTool(this._repo);

  final ReminderRepository _repo;

  @override
  String get name => 'create_reminder';

  @override
  String get displayName => 'Create Task or Reminder';

  @override
  String get category => 'productivity';

  @override
  String get description =>
      'Saves a task or timed reminder in Velora. Include triggerAtIso for a timed notification alert '
      '(always call get_current_datetime first for relative times), or omit triggerAtIso to save a reference-only task without an alert.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.localMutation;

  @override
  Map<String, ToolParamSpec> get parameters => const {
        'title': ToolParamSpec(
          type: 'string',
          required: true,
          description:
              'Clear task or reminder title, e.g. "Pay the electricity bill".',
        ),
        'triggerAtIso': ToolParamSpec(
          type: 'string',
          required: false,
          description:
              'Optional future local date-time in ISO-8601 format (e.g. "2026-12-09T11:00:00"). Omit for a task with no alert.',
        ),
        'notes': ToolParamSpec(
          type: 'string',
          required: false,
          description: 'Optional extra details or checklist notes.',
        ),
        'repeatRule': ToolParamSpec(
          type: 'string',
          required: false,
          enumValues: ['none', 'daily', 'weekly'],
          description:
              'Optional recurrence interval for timed reminders: none, daily, or weekly.',
        ),
      };

  @override
  ToolResult? preflightValidate(
    Map<String, dynamic> validatedArgs,
    AgentContext context,
  ) {
    final rawIso = validatedArgs['triggerAtIso'] as String?;
    if (rawIso == null || rawIso.trim().isEmpty) {
      return null; // Reference-only task: no timestamp validation required.
    }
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
        hint:
            'Calculate the upcoming future timestamp and call create_reminder again.',
      );
    }
    return null;
  }

  @override
  ToolConfirmationPreview buildConfirmationPreview(
    Map<String, dynamic> validatedArgs,
  ) {
    final title = validatedArgs['title'] as String;
    final rawIso = validatedArgs['triggerAtIso'] as String?;
    final triggerAt = _parseTriggerIso(rawIso);
    if (triggerAt == null) {
      return ToolConfirmationPreview(
        title: title,
        subtitle: 'Task · No alert',
        summary: 'Save task "$title" (without a reminder alert)',
      );
    }
    final repeat = _parseRepeatRule(validatedArgs['repeatRule'] as String?);
    final timeStr = _formatReminderTime(triggerAt);
    final repeatSuffix = repeat == ReminderRepeatRule.none
        ? ''
        : ' · Repeats ${repeat.name}';
    return ToolConfirmationPreview(
      title: title,
      subtitle: '$timeStr$repeatSuffix',
      summary:
          'Create reminder "$title" for $timeStr${repeat == ReminderRepeatRule.none ? '' : ' (repeating ${repeat.name})'}',
    );
  }

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final title = invocation.args['title'] as String;
    final rawIso = invocation.args['triggerAtIso'] as String?;
    final notes = (invocation.args['notes'] as String?) ?? '';
    final repeatRule =
        _parseRepeatRule(invocation.args['repeatRule'] as String?);

    final preflight = preflightValidate(invocation.args, context);
    if (preflight != null) return preflight;

    final triggerAt = _parseTriggerIso(rawIso);
    final now = context.now().toLocal();

    if (context.cancellationToken.isCancelled) {
      return ToolResult.error(
        errorCode: 'CANCELLED',
        message: 'Task creation was cancelled.',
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

    if (triggerAt == null) {
      return ToolResult.success(
        data: {
          'reminder': _reminderJson(outcome.reminder),
          if (outcome.deduplicated) 'alreadyExisted': true,
        },
        userMessage: outcome.deduplicated
            ? 'Task "$title" is already saved.'
            : 'Saved task "$title" without an alert.',
        uiCardTitle: title,
        uiCardSubtitle: outcome.deduplicated
            ? 'Task already saved · No alert'
            : 'Task saved · No alert',
      );
    }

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
          if (outcome.deduplicated) 'alreadyExisted': true,
        },
        uiCardTitle: 'Permission needed: $title',
        uiCardSubtitle: _formatReminderTime(triggerAt),
      );
    }

    return ToolResult.success(
      data: {
        'reminder': _reminderJson(outcome.reminder),
        if (outcome.deduplicated) 'alreadyExisted': true,
      },
      userMessage: outcome.deduplicated
          ? 'Reminder "$title" is already scheduled for ${_formatReminderTime(triggerAt)}.'
          : 'Reminder "$title" scheduled for ${_formatReminderTime(triggerAt)}.',
      uiCardTitle: title,
      uiCardSubtitle: outcome.deduplicated
          ? 'Already set · ${_formatReminderTime(triggerAt)}'
          : 'Reminder set · ${_formatReminderTime(triggerAt)}',
    );
  }
}

/// Lists saved tasks and reminders from local storage.
class ListRemindersTool extends AgentTool {
  ListRemindersTool(this._repo);

  final ReminderRepository _repo;

  @override
  String get name => 'list_reminders';

  @override
  String get displayName => 'List Tasks & Reminders';

  @override
  String get category => 'productivity';

  @override
  String get description =>
      'Lists saved tasks and reminders so you can read, verify, update, complete, or delete them.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.readOnly;

  @override
  Map<String, ToolParamSpec> get parameters => const {
        'includeCompleted': ToolParamSpec(
          type: 'boolean',
          required: false,
          description: 'If true, includes completed items as well.',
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
          ? 'No active tasks or reminders found.'
          : 'Found ${items.length} item(s).',
      uiCardTitle: 'Tasks & Reminders',
      uiCardSubtitle: '${items.length} item(s)',
    );
  }
}

/// Updates an existing task or reminder's title, time, alert status, notes, or recurrence.
class UpdateReminderTool extends AgentTool {
  UpdateReminderTool(this._repo);

  final ReminderRepository _repo;

  @override
  String get name => 'update_reminder';

  @override
  String get displayName => 'Update Task or Reminder';

  @override
  String get category => 'productivity';

  @override
  String get description =>
      'Updates an existing task or reminder by ID (title, time, notes, repeat rule, or removing its alert). '
      'Call list_reminders first if you do not have the item ID.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.localMutation;

  @override
  Map<String, ToolParamSpec> get parameters => const {
        'id': ToolParamSpec(
          type: 'integer',
          required: true,
          minInt: 1,
          description: 'Numeric ID of the task or reminder to update.',
        ),
        'title': ToolParamSpec(
          type: 'string',
          required: false,
          description: 'Updated title.',
        ),
        'triggerAtIso': ToolParamSpec(
          type: 'string',
          required: false,
          description: 'Updated future ISO-8601 date-time to schedule an alert.',
        ),
        'clearAlert': ToolParamSpec(
          type: 'boolean',
          required: false,
          description:
              'Set true to remove the timed alert and keep this item as a reference task.',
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
  ToolResult? preflightValidate(
    Map<String, dynamic> validatedArgs,
    AgentContext context,
  ) {
    final rawIso = validatedArgs['triggerAtIso'] as String?;
    if (rawIso == null || rawIso.trim().isEmpty) return null;
    final nextTrigger = _parseTriggerIso(rawIso);
    if (nextTrigger == null) {
      return ToolResult.error(
        errorCode: 'INVALID_TIMESTAMP',
        retryable: true,
        message: 'Could not parse "$rawIso" as an ISO-8601 date-time.',
      );
    }
    if (!nextTrigger.isAfter(context.now().toLocal())) {
      return ToolResult.error(
        errorCode: 'PAST_TIMESTAMP',
        retryable: true,
        message: 'Updated trigger time must be in the future.',
      );
    }
    return null;
  }

  @override
  ToolConfirmationPreview buildConfirmationPreview(
    Map<String, dynamic> validatedArgs,
  ) {
    final id = validatedArgs['id'] as int;
    final title = validatedArgs['title'] as String?;
    final clearAlert = validatedArgs['clearAlert'] == true;
    final rawIso = validatedArgs['triggerAtIso'] as String?;
    final triggerAt = _parseTriggerIso(rawIso);
    final timeStr = clearAlert
        ? 'Remove alert (task only)'
        : (triggerAt != null ? _formatReminderTime(triggerAt) : null);
    final details = [
      if (title != null && title.isNotEmpty) '"$title"',
      ?timeStr,
    ].join(' · ');
    return ToolConfirmationPreview(
      title: title ?? 'Update item #$id',
      subtitle: details.isEmpty ? 'Update item #$id' : details,
      summary: 'Update item #$id${details.isEmpty ? '' : ' to $details'}',
    );
  }

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final id = invocation.args['id'] as int;
    final preflight = preflightValidate(invocation.args, context);
    if (preflight != null) return preflight;

    final rawIso = invocation.args['triggerAtIso'] as String?;
    final clearAlert = invocation.args['clearAlert'] == true;
    final nextTrigger = _parseTriggerIso(rawIso);
    final now = context.now().toLocal();

    final outcome = await _repo.updateReminder(
      id: id,
      title: invocation.args['title'] as String?,
      notes: invocation.args['notes'] as String?,
      triggerAt: nextTrigger,
      clearAlert: clearAlert,
      repeatRule: invocation.args['repeatRule'] != null
          ? _parseRepeatRule(invocation.args['repeatRule'] as String?)
          : null,
      now: now,
    );

    if (outcome == null) {
      return ToolResult.error(
        errorCode: 'NOT_FOUND',
        message: 'No task or reminder exists with ID $id.',
      );
    }

    if (outcome.permissionError != null) {
      final err = outcome.permissionError!;
      return ToolResult.error(
        errorCode: err.errorCode ?? 'PERMISSION_REQUIRED',
        requiredActionType: err.requiredActionType,
        requiredActionLabel: err.requiredActionLabel,
        message:
            'Updated "${outcome.reminder.title}", pending permission: ${err.userMessage}',
        data: {'reminder': _reminderJson(outcome.reminder)},
        uiCardTitle: 'Permission needed: ${outcome.reminder.title}',
        uiCardSubtitle: outcome.reminder.hasAlert
            ? _formatReminderTime(outcome.reminder.triggerAt)
            : 'Task · No alert',
      );
    }

    final subtitle = outcome.reminder.hasAlert
        ? _formatReminderTime(outcome.reminder.triggerAt)
        : 'Task · No alert';
    return ToolResult.success(
      data: {'reminder': _reminderJson(outcome.reminder)},
      userMessage: outcome.reminder.hasAlert
          ? 'Updated "${outcome.reminder.title}" for $subtitle.'
          : 'Updated task "${outcome.reminder.title}" (no alert).',
      uiCardTitle: 'Updated · ${outcome.reminder.title}',
      uiCardSubtitle: subtitle,
    );
  }
}

/// Marks a task or reminder as completed and cancels its OS alarm.
class CompleteReminderTool extends AgentTool {
  CompleteReminderTool(this._repo);

  final ReminderRepository _repo;

  @override
  String get name => 'complete_reminder';

  @override
  String get displayName => 'Complete Task or Reminder';

  @override
  String get category => 'productivity';

  @override
  String get description =>
      'Marks a task or reminder complete by ID and cancels any pending alarm.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.localMutation;

  @override
  Map<String, ToolParamSpec> get parameters => const {
        'id': ToolParamSpec(
          type: 'integer',
          required: true,
          minInt: 1,
          description: 'Numeric ID of the item to mark complete.',
        ),
      };

  @override
  ToolConfirmationPreview buildConfirmationPreview(
    Map<String, dynamic> validatedArgs,
  ) {
    final id = validatedArgs['id'] as int;
    return ToolConfirmationPreview(
      title: 'Complete item #$id',
      subtitle: 'Mark done and cancel any alert',
      summary: 'Mark item #$id as completed',
    );
  }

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
        message: 'No task or reminder exists with ID $id.',
      );
    }
    return ToolResult.success(
      data: {'reminder': _reminderJson(completed)},
      userMessage: 'Marked "${completed.title}" as completed.',
      uiCardTitle: 'Completed · ${completed.title}',
    );
  }
}

/// Deletes a task or reminder permanently and cancels its OS alarm.
class DeleteReminderTool extends AgentTool {
  DeleteReminderTool(this._repo);

  final ReminderRepository _repo;

  @override
  String get name => 'delete_reminder';

  @override
  String get displayName => 'Delete Task or Reminder';

  @override
  String get category => 'productivity';

  @override
  String get description =>
      'Deletes a task or reminder by ID and cancels any scheduled alarm notification.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.localMutation;

  @override
  Map<String, ToolParamSpec> get parameters => const {
        'id': ToolParamSpec(
          type: 'integer',
          required: true,
          minInt: 1,
          description: 'Numeric ID of the item to delete.',
        ),
      };

  @override
  ToolConfirmationPreview buildConfirmationPreview(
    Map<String, dynamic> validatedArgs,
  ) {
    final id = validatedArgs['id'] as int;
    return ToolConfirmationPreview(
      title: 'Delete item #$id',
      subtitle: 'Remove permanently',
      summary: 'Permanently delete item #$id',
    );
  }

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
        message: 'No task or reminder exists with ID $id.',
      );
    }
    return ToolResult.success(
      data: {'deletedId': id},
      userMessage: 'Item deleted.',
      uiCardTitle: 'Deleted item #$id',
    );
  }
}
