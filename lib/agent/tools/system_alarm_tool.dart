import '../core/agent_tool.dart';

/// Creates an alarm directly in the device's native system Clock app.
class SetSystemAlarmTool extends AgentTool {
  static const Map<String, int> _dayToAndroidCalendar = {
    'SUN': 1,
    'MON': 2,
    'TUE': 3,
    'WED': 4,
    'THU': 5,
    'FRI': 6,
    'SAT': 7,
  };

  @override
  String get name => 'set_system_alarm';

  @override
  String get displayName => 'System Alarm';

  @override
  String get category => 'system';

  @override
  String get description =>
      'Sets an alarm inside the user\'s native system Clock app (NOT inside Velora). '
      'Use when the user asks to set, wake up with, or create an alarm clock.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.externalLaunch;

  @override
  List<ToolPermission> get requiredPermissions =>
      const [ToolPermission.systemClockApp];

  @override
  Map<String, ToolParamSpec> get parameters => const {
        'hour': ToolParamSpec(
          type: 'integer',
          required: true,
          minInt: 0,
          maxInt: 23,
          description: 'Hour in 24-hour format (0 to 23).',
        ),
        'minute': ToolParamSpec(
          type: 'integer',
          required: true,
          minInt: 0,
          maxInt: 59,
          description: 'Minute of the hour (0 to 59).',
        ),
        'label': ToolParamSpec(
          type: 'string',
          required: false,
          description: 'Optional alarm label shown in the Clock app.',
        ),
        'days': ToolParamSpec(
          type: 'array',
          required: false,
          itemType: 'string',
          itemEnumValues: ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'],
          description:
              'Optional repeating weekdays, e.g. ["MON","TUE","WED","THU","FRI"].',
        ),
      };

  @override
  ToolConfirmationPreview buildConfirmationPreview(
    Map<String, dynamic> validatedArgs,
  ) {
    final hour = validatedArgs['hour'] as int;
    final minute = validatedArgs['minute'] as int;
    final label = validatedArgs['label'] as String?;
    final rawDays = validatedArgs['days'] as List<dynamic>?;
    final hour12 = hour % 12 == 0 ? 12 : hour % 12;
    final amPm = hour >= 12 ? 'PM' : 'AM';
    final formatted = '$hour12:${minute.toString().padLeft(2, '0')} $amPm';
    final title = (label != null && label.isNotEmpty)
        ? '$formatted · $label'
        : 'Alarm · $formatted';
    final daysStr = (rawDays != null && rawDays.isNotEmpty)
        ? ' (${rawDays.join(', ')})'
        : '';
    return ToolConfirmationPreview(
      title: title,
      subtitle: 'System Clock$daysStr',
      summary:
          'Set system Clock alarm for $formatted${label != null && label.isNotEmpty ? ' labeled "$label"' : ''}$daysStr',
    );
  }

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final permError = await context.permissionCoordinator.checkPermissions(
      requiredPermissions,
    );
    if (permError != null) return permError;
    if (context.cancellationToken.isCancelled) {
      return ToolResult.error(
        errorCode: 'CANCELLED',
        message: 'Alarm creation cancelled.',
      );
    }

    final hour = invocation.args['hour'] as int;
    final minute = invocation.args['minute'] as int;
    final label = invocation.args['label'] as String?;
    final rawDays = invocation.args['days'] as List<dynamic>?;
    final androidDays = rawDays
        ?.map((d) => _dayToAndroidCalendar[d as String])
        .whereType<int>()
        .toList();

    final outcome = await context.permissionCoordinator.bridge.setSystemAlarm(
      hour: hour,
      minute: minute,
      label: label,
      days: androidDays,
      skipUi: true,
    );

    final hour12 = hour % 12 == 0 ? 12 : hour % 12;
    final amPm = hour >= 12 ? 'PM' : 'AM';
    final formatted = '$hour12:${minute.toString().padLeft(2, '0')} $amPm';
    final title = (label != null && label.isNotEmpty)
        ? '$formatted · $label'
        : formatted;

    if (!outcome.ok) {
      return ToolResult.error(
        errorCode: outcome.errorCode ?? 'ALARM_FAILED',
        message: outcome.message,
        uiCardTitle: 'System Alarm failed',
        uiCardSubtitle: title,
      );
    }

    return ToolResult.success(
      data: {
        'hour': hour,
        'minute': minute,
        'formattedTime': formatted,
        'label': ?label,
        'days': ?rawDays,
        'launchedClockUi': outcome.launchedClockUi,
        'fallbackNotificationPosted': outcome.fallbackNotificationPosted,
      },
      userMessage: outcome.message,
      uiCardTitle: outcome.fallbackNotificationPosted
          ? 'Confirm Alarm Notification'
          : 'Alarm set · System Clock',
      uiCardSubtitle: title,
    );
  }
}

/// Opens the device's native system Clock alarms list.
class OpenSystemAlarmsTool extends AgentTool {
  @override
  String get name => 'open_system_alarms';

  @override
  String get displayName => 'View System Alarms';

  @override
  String get category => 'system';

  @override
  String get description =>
      'Opens the device\'s native Clock app to show existing alarms.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.externalLaunch;

  @override
  bool get requiresConfirmation => false;

  @override
  List<ToolPermission> get requiredPermissions =>
      const [ToolPermission.systemClockApp];

  @override
  Map<String, ToolParamSpec> get parameters => const {};

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final permError = await context.permissionCoordinator.checkPermissions(
      requiredPermissions,
    );
    if (permError != null) return permError;

    final outcome =
        await context.permissionCoordinator.bridge.openSystemAlarms();
    if (!outcome.ok) {
      return ToolResult.error(
        errorCode: outcome.errorCode ?? 'OPEN_ALARMS_FAILED',
        message: outcome.message,
      );
    }
    return ToolResult.success(
      data: {'launchedClockUi': outcome.launchedClockUi},
      userMessage: outcome.message,
      uiCardTitle: 'System Clock',
      uiCardSubtitle: 'Opened alarms view',
    );
  }
}
