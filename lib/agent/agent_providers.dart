import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/database.dart';
import '../data/reminder_repository.dart';
import '../providers/history_provider.dart';
import 'core/permission_coordinator.dart';
import 'core/tool_registry.dart';
import 'tools/communication_tools.dart';
import 'tools/datetime_tool.dart';
import 'tools/end_conversation_tool.dart';
import 'tools/exit_app_tool.dart';
import 'tools/navigate_screen_tool.dart';
import 'tools/reminder_tools.dart';
import 'tools/system_alarm_tool.dart';
import 'tools/web_search_tool.dart';

/// Special built-in capability ID stored in `disabledToolIds` for Gemini Live
/// Google Search grounding.
const String kWebSearchToolId = 'web_search';

final nativeToolBridgeProvider = Provider<NativeToolBridge>((ref) {
  return MethodChannelNativeToolBridge();
});

final permissionCoordinatorProvider = Provider<PermissionCoordinator>((ref) {
  return PermissionCoordinator(ref.watch(nativeToolBridgeProvider));
});

final endCallDispatcherProvider = Provider<EndCallDispatcher>((ref) {
  return EndCallDispatcher();
});

final appExitDispatcherProvider = Provider<AppExitDispatcher>((ref) {
  return AppExitDispatcher();
});

final appNavigationDispatcherProvider = Provider<AppNavigationDispatcher>((ref) {
  return AppNavigationDispatcher();
});

final reminderRepositoryProvider = Provider<ReminderRepository>((ref) {
  final db = ref.watch(databaseProvider);
  final bridge = ref.watch(nativeToolBridgeProvider);
  final perms = ref.watch(permissionCoordinatorProvider);
  final repo = ReminderRepository(db, bridge, perms);

  const channel = MethodChannel('dev.akhlasahmed.velora.flutter/tools');
  channel.setMethodCallHandler((call) async {
    switch (call.method) {
      case 'onReminderEvent':
        final args = call.arguments as Map<dynamic, dynamic>?;
        final id = (args?['id'] as num?)?.toInt();
        final event = args?['event'] as String?;
        final rawMillis = (args?['triggerAtMillis'] as num?)?.toInt();
        if (id != null && event != null) {
          await repo.handleNativeReminderEvent(
            id,
            event,
            rawMillis == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(rawMillis),
          );
        }
        break;
      case 'onPermissionStatusChanged':
        await repo.activatePendingPermissionReminders();
        ref.invalidate(toolPermissionStatusProvider);
        break;
    }
  });

  ref.onDispose(() => channel.setMethodCallHandler(null));
  unawaited(repo.activatePendingPermissionReminders());
  return repo;
});

final remindersStreamProvider = StreamProvider<List<Reminder>>((ref) {
  return ref.watch(reminderRepositoryProvider).watchReminders();
});

final toolPermissionStatusProvider =
    FutureProvider<ToolPermissionStatus>((ref) {
  return ref.watch(permissionCoordinatorProvider).getStatus();
});

final toolRegistryProvider = Provider<ToolRegistry>((ref) {
  final reminders = ref.watch(reminderRepositoryProvider);
  final endCallDispatcher = ref.watch(endCallDispatcherProvider);
  final appExitDispatcher = ref.watch(appExitDispatcherProvider);
  final navDispatcher = ref.watch(appNavigationDispatcherProvider);
  final registry = ToolRegistry();
  registry.registerAll([
    NavigateToAppScreenTool(navDispatcher),
    WebSearchTool(),
    GetCurrentDateTimeTool(),
    SetSystemAlarmTool(),
    OpenSystemAlarmsTool(),
    CreateReminderTool(reminders),
    ListRemindersTool(reminders),
    UpdateReminderTool(reminders),
    CompleteReminderTool(reminders),
    DeleteReminderTool(reminders),
    SearchContactsTool(),
    CallContactTool(),
    SendWhatsAppTool(),
    SendSmsTool(),
    SendEmailTool(),
    EndConversationTool(endCallDispatcher),
    ExitAppTool(appExitDispatcher),
  ]);
  return registry;
});
