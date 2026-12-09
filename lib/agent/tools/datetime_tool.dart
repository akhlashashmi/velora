import '../core/agent_tool.dart';

/// Read-only clock utility giving the agent exact local date, time, and timezone.
class GetCurrentDateTimeTool extends AgentTool {
  static const List<String> _weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  @override
  String get name => 'get_current_datetime';

  @override
  String get displayName => 'Current Date & Time';

  @override
  String get category => 'utilities';

  @override
  String get description =>
      'Returns the device\'s exact current local date, time, weekday, and timezone offset. '
      'Call this before calculating relative times like "tomorrow morning", "in 20 minutes", or "next Friday".';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.readOnly;

  @override
  Map<String, ToolParamSpec> get parameters => const {};

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final now = context.now().toLocal();
    final offset = now.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final absMinutes = offset.inMinutes.abs();
    final offH = (absMinutes ~/ 60).toString().padLeft(2, '0');
    final offM = (absMinutes % 60).toString().padLeft(2, '0');
    final isoWithOffset = '${now.toIso8601String().split('.').first}$sign$offH:$offM';

    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final hour12 = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final amPm = now.hour >= 12 ? 'PM' : 'AM';

    return ToolResult.success(
      data: {
        'localIso': isoWithOffset,
        'date':
            '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
        'time24h': '$hh:$mm',
        'time12h': '$hour12:$mm $amPm',
        'weekday': _weekdays[now.weekday - 1],
        'timezoneName': now.timeZoneName,
        'utcOffset': '$sign$offH:$offM',
      },
      uiCardTitle: '$hour12:$mm $amPm',
      uiCardSubtitle: '${_weekdays[now.weekday - 1]} (${now.timeZoneName})',
    );
  }
}
