import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/agent/core/agent_orchestrator.dart';
import 'package:velora/agent/core/agent_tool.dart';
import 'package:velora/agent/core/permission_coordinator.dart';
import 'package:velora/agent/core/tool_registry.dart';
import 'package:velora/agent/tools/datetime_tool.dart';
import 'package:velora/agent/tools/end_conversation_tool.dart';
import 'package:velora/agent/tools/web_search_tool.dart';
import 'package:velora/agent/tools/reminder_tools.dart';
import 'package:velora/agent/tools/system_alarm_tool.dart';
import 'package:velora/data/conversation_repository.dart';
import 'package:velora/data/database.dart';
import 'package:velora/data/reminder_repository.dart';
import 'package:velora/models/session_state.dart';
import 'package:velora/services/gemini_live_service.dart';

class _TestNativeToolBridge implements NativeToolBridge {
  bool supported = true;
  bool notificationsGranted = true;
  bool exactAlarmsGranted = true;
  bool clockAppAvailable = true;
  bool simulateLockScreenFallback = false;

  final List<Map<String, dynamic>> alarmCalls = [];
  final List<int> scheduledReminderIds = [];
  final List<int> cancelledReminderIds = [];

  @override
  bool get isSupported => supported;

  @override
  Future<ToolPermissionStatus> getPermissionsStatus() async {
    return ToolPermissionStatus(
      supported: supported,
      notificationsGranted: notificationsGranted,
      exactAlarmsGranted: exactAlarmsGranted,
      clockAppAvailable: clockAppAvailable,
    );
  }

  @override
  Future<bool> requestNotificationPermission() async {
    notificationsGranted = true;
    return true;
  }

  @override
  Future<bool> requestExactAlarmPermission() async {
    exactAlarmsGranted = true;
    return true;
  }

  @override
  Future<SystemAlarmLaunchResult> setSystemAlarm({
    required int hour,
    required int minute,
    String? label,
    List<int>? days,
    bool skipUi = false,
  }) async {
    alarmCalls.add({
      'hour': hour,
      'minute': minute,
      'label': label,
      'days': days,
      'skipUi': skipUi,
    });
    if (!clockAppAvailable) {
      return const SystemAlarmLaunchResult(
        ok: false,
        errorCode: 'NO_CLOCK_APP',
        message: 'No clock app available.',
      );
    }
    if (simulateLockScreenFallback) {
      return const SystemAlarmLaunchResult(
        ok: true,
        launchedClockUi: false,
        fallbackNotificationPosted: true,
        message: 'Posted a notification to confirm the alarm in Clock.',
      );
    }
    return const SystemAlarmLaunchResult(
      ok: true,
      launchedClockUi: true,
      message: 'Opened Clock app.',
    );
  }

  @override
  Future<SystemAlarmLaunchResult> openSystemAlarms() async =>
      const SystemAlarmLaunchResult(
        ok: true,
        launchedClockUi: true,
        message: 'Opened alarms.',
      );

  @override
  Future<bool> scheduleReminderAlarm({
    required int reminderId,
    required String title,
    required String notes,
    required int triggerAtMillis,
    required String repeatRule,
  }) async {
    if (!exactAlarmsGranted || !notificationsGranted) return false;
    scheduledReminderIds.add(reminderId);
    return true;
  }

  @override
  Future<void> cancelReminderAlarm(int reminderId) async {
    cancelledReminderIds.add(reminderId);
  }

  final List<Map<String, dynamic>> pendingNativeEvents = [];

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> sendTestNotification() async => true;

  @override
  Future<bool> scheduleTestReminder({int delaySeconds = 10}) async => true;

  @override
  Future<void> syncScheduledReminders(List<Map<String, dynamic>> reminders) async {}

  @override
  Future<List<Map<String, dynamic>>> drainPendingReminderEvents() async {
    final copy = List<Map<String, dynamic>>.from(pendingNativeEvents);
    pendingNativeEvents.clear();
    return copy;
  }

  @override
  Future<bool> requestContactsPermission() async => true;

  @override
  Future<List<Map<String, dynamic>>> searchContacts(
    String query, {
    int limit = 5,
  }) async => const [];

  @override
  Future<CommunicationLaunchResult> openDialer(String phoneNumber) async =>
      const CommunicationLaunchResult(ok: true, message: 'Opened dialer');

  @override
  Future<CommunicationLaunchResult> composeSms({
    required String phoneNumber,
    required String message,
  }) async => const CommunicationLaunchResult(ok: true, message: 'Opened SMS');

  @override
  Future<CommunicationLaunchResult> composeWhatsApp({
    required String phoneNumber,
    required String message,
  }) async =>
      const CommunicationLaunchResult(ok: true, message: 'Opened WhatsApp');

  @override
  Future<CommunicationLaunchResult> composeEmail({
    required String to,
    required String subject,
    required String body,
  }) async =>
      const CommunicationLaunchResult(ok: true, message: 'Opened Email');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('GetCurrentDateTimeTool returns structured local clock context', () async {
    final bridge = _TestNativeToolBridge();
    final tool = GetCurrentDateTimeTool();
    final fixedNow = DateTime(2026, 12, 9, 14, 5);
    final result = await tool.execute(
      const ToolInvocation(
        callId: 't1',
        toolName: 'get_current_datetime',
        args: {},
        stepNumber: 1,
      ),
      AgentContext(
        now: () => fixedNow,
        cancellationToken: CancellationToken(),
        permissionCoordinator: PermissionCoordinator(bridge),
      ),
    );
    expect(result.ok, isTrue);
    expect(result.data['date'], '2026-12-09');
    expect(result.data['time24h'], '14:05');
    expect(result.data['time12h'], '2:05 PM');
    expect(result.data['weekday'], 'Wednesday');
  });

  test('SetSystemAlarmTool launches native clock app with weekday mapping & fallback', () async {
    final bridge = _TestNativeToolBridge();
    final perms = PermissionCoordinator(bridge);
    final tool = SetSystemAlarmTool();
    final ctx = AgentContext(
      now: DateTime.now,
      cancellationToken: CancellationToken(),
      permissionCoordinator: perms,
    );

    final res = await tool.execute(
      const ToolInvocation(
        callId: 'a1',
        toolName: 'set_system_alarm',
        args: {
          'hour': 6,
          'minute': 30,
          'label': 'Morning Workout',
          'days': ['MON', 'WED'],
        },
        stepNumber: 1,
      ),
      ctx,
    );
    expect(res.ok, isTrue);
    expect(res.data['launchedClockUi'], isTrue);
    expect(bridge.alarmCalls.single['days'], [2, 4]);
    expect(bridge.alarmCalls.single['skipUi'], isTrue);

    // Locked screen / BAL restriction falls back cleanly to notification confirmation.
    bridge.simulateLockScreenFallback = true;
    final lockedRes = await tool.execute(
      const ToolInvocation(
        callId: 'a2',
        toolName: 'set_system_alarm',
        args: {'hour': 7, 'minute': 0},
        stepNumber: 1,
      ),
      ctx,
    );
    expect(lockedRes.ok, isTrue);
    expect(lockedRes.data['fallbackNotificationPosted'], isTrue);
  });

  test('Reminder tools persist in Drift, enforce exact-alarm permission, and auto-arm on grant', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final bridge = _TestNativeToolBridge()..exactAlarmsGranted = false;
    final perms = PermissionCoordinator(bridge);
    final repo = ReminderRepository(db, bridge, perms);
    final now = DateTime(2026, 12, 9, 10, 0);
    final ctx = AgentContext(
      now: () => now,
      cancellationToken: CancellationToken(),
      permissionCoordinator: perms,
    );

    final create = CreateReminderTool(repo);
    final list = ListRemindersTool(repo);
    final update = UpdateReminderTool(repo);
    final complete = CompleteReminderTool(repo);
    final delete = DeleteReminderTool(repo);

    // 1. Past timestamp is rejected before writing DB.
    final pastRes = await create.execute(
      const ToolInvocation(
        callId: 'r0',
        toolName: 'create_reminder',
        args: {
          'title': 'Stale task',
          'triggerAtIso': '2026-12-09T09:00:00',
        },
        stepNumber: 1,
      ),
      ctx,
    );
    expect(pastRes.ok, isFalse);
    expect(pastRes.errorCode, 'PAST_TIMESTAMP');
    expect(await repo.listReminders(), isEmpty);

    // 2. Missing exact alarm permission saves reminder in pendingPermission state + returns CTA.
    final permBlocked = await create.execute(
      const ToolInvocation(
        callId: 'r1',
        toolName: 'create_reminder',
        args: {
          'title': 'Pay the electricity bill',
          'triggerAtIso': '2026-12-10T11:00:00',
        },
        stepNumber: 1,
      ),
      ctx,
    );
    expect(permBlocked.ok, isFalse);
    expect(permBlocked.errorCode, 'EXACT_ALARM_PERMISSION_REQUIRED');
    expect(permBlocked.requiredActionType, 'exactAlarmPermission');

    var stored = await repo.listReminders();
    expect(stored, hasLength(1));
    expect(stored.single.status, ReminderStatus.pendingPermission);
    expect(bridge.scheduledReminderIds, isEmpty);

    // 3. Granting exact alarm permission automatically arms pending reminders.
    await perms.requestExactAlarmPermission();
    final activatedCount = await repo.activatePendingPermissionReminders(now: now);
    expect(activatedCount, 1);
    stored = await repo.listReminders();
    expect(stored.single.status, ReminderStatus.scheduled);
    expect(bridge.scheduledReminderIds, [stored.single.id]);

    // 4. List -> Update -> Complete -> Delete CRUD lifecycle.
    final listRes = await list.execute(
      const ToolInvocation(
        callId: 'r2',
        toolName: 'list_reminders',
        args: {},
        stepNumber: 1,
      ),
      ctx,
    );
    expect(listRes.data['count'], 1);

    final id = stored.single.id;
    final updRes = await update.execute(
      ToolInvocation(
        callId: 'r3',
        toolName: 'update_reminder',
        args: {'id': id, 'title': 'Pay internet bill', 'repeatRule': 'daily'},
        stepNumber: 1,
      ),
      ctx,
    );
    expect(updRes.ok, isTrue);

    final compRes = await complete.execute(
      ToolInvocation(
        callId: 'r4',
        toolName: 'complete_reminder',
        args: {'id': id},
        stepNumber: 1,
      ),
      ctx,
    );
    expect(compRes.ok, isTrue);
    expect(bridge.cancelledReminderIds, contains(id));

    final delRes = await delete.execute(
      ToolInvocation(
        callId: 'r5',
        toolName: 'delete_reminder',
        args: {'id': id},
        stepNumber: 1,
      ),
      ctx,
    );
    expect(delRes.ok, isTrue);
    expect(await repo.listReminders(includeCompleted: true), isEmpty);
  });

  test('ReminderRepository deduplicates identical active reminders on retry', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final bridge = _TestNativeToolBridge();
    final repo = ReminderRepository(db, bridge, PermissionCoordinator(bridge));
    final now = DateTime(2026, 12, 9, 10, 0);
    final trigger = DateTime(2026, 12, 10, 5, 31);

    final first = await repo.createReminder(
      title: 'Fajr Prayer',
      triggerAt: trigger,
      now: now,
    );
    final second = await repo.createReminder(
      title: '  fajr prayer ',
      triggerAt: trigger.add(const Duration(seconds: 15)),
      now: now,
    );

    expect(first.deduplicated, isFalse);
    expect(second.deduplicated, isTrue);
    expect(second.reminder.id, first.reminder.id);
    expect(await repo.listReminders(), hasLength(1));
  });

  test('GeminiLiveService serializes BLOCKING ReAct tools and relays toolCall/toolResponse over WebSocket', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final connections = StreamIterator(server.asyncMap(WebSocketTransformer.upgrade));
    addTearDown(connections.cancel);

    final registry = ToolRegistry()..register(GetCurrentDateTimeTool());
    final service = GeminiLiveService(
      apiKey: 'test-key',
      functionDeclarations: registry.buildFunctionDeclarations(),
      connectSocket: (_) => GeminiLiveService.openSocket(
        Uri.parse('ws://127.0.0.1:${server.port}'),
      ),
    );
    addTearDown(service.dispose);

    final toolCallsReceived = <List<LiveToolCall>>[];
    final cancellations = <List<String>>[];
    service.toolCalls.listen(toolCallsReceived.add);
    service.toolCallCancellations.listen(cancellations.add);

    final connectFuture = service.connect();
    expect(await connections.moveNext(), isTrue);
    final socket = connections.current;
    final messages = StreamIterator(socket.map((d) => jsonDecode(d as String) as Map<String, dynamic>));
    await connectFuture;

    expect(await messages.moveNext(), isTrue);
    final setup = messages.current['setup'] as Map<String, dynamic>;
    final tools = setup['tools'] as List<dynamic>;
    final decls = (tools.single as Map<String, dynamic>)['functionDeclarations'] as List<dynamic>;
    expect(decls.single['name'], 'get_current_datetime');
    expect(decls.single['behavior'], 'BLOCKING');

    final setupDone = service.onSetupComplete.first;
    socket.add(jsonEncode({'setupComplete': <String, dynamic>{}}));
    await setupDone;

    socket.add(jsonEncode({
      'toolCall': {
        'functionCalls': [
          {'id': 'call-42', 'name': 'get_current_datetime', 'args': <String, dynamic>{}},
        ],
      },
    }));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(toolCallsReceived.single.single.id, 'call-42');

    expect(
      service.sendToolResponses([
        {
          'id': 'call-42',
          'name': 'get_current_datetime',
          'response': {'ok': true, 'date': '2026-12-09'},
        },
      ]),
      isTrue,
    );

    expect(await messages.moveNext(), isTrue);
    final resp = messages.current['toolResponse'] as Map<String, dynamic>;
    expect((resp['functionResponses'] as List<dynamic>).single['id'], 'call-42');

    socket.add(jsonEncode({
      'toolCallCancellation': {'ids': ['call-42']},
    }));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(cancellations.single, ['call-42']);
  });

  test('reconcileWithNativeStorage drains background fired/snoozed events into Drift', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final bridge = _TestNativeToolBridge();
    final perms = PermissionCoordinator(bridge);
    final repo = ReminderRepository(db, bridge, perms);
    final now = DateTime(2026, 12, 9, 10, 0);

    final created = await repo.createReminder(
      title: 'Take medicine',
      triggerAt: now.add(const Duration(minutes: 30)),
      now: now,
    );
    expect(created.scheduledExact, isTrue);

    // Simulate background BroadcastReceiver firing while Flutter was closed.
    bridge.pendingNativeEvents.add({
      'id': created.reminder.id,
      'event': 'fired',
    });

    await repo.reconcileWithNativeStorage(now: now.add(const Duration(minutes: 35)));
    final refreshed = await repo.getById(created.reminder.id);
    expect(refreshed?.status, ReminderStatus.completed);
  });

  test('create_reminder without triggerAtIso saves a reference-only task without OS alarms', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final bridge = _TestNativeToolBridge()
      ..notificationsGranted = false
      ..exactAlarmsGranted = false;
    final repo = ReminderRepository(db, bridge, PermissionCoordinator(bridge));
    final outcome = await repo.createReminder(
      title: 'Buy coffee beans',
      notes: 'Medium roast',
      triggerAt: null,
    );

    expect(outcome.permissionError, isNull);
    expect(outcome.reminder.isTaskOnly, isTrue);
    expect(outcome.reminder.hasAlert, isFalse);
    expect(bridge.scheduledReminderIds, isEmpty);
  });

test('EndConversationTool auto-runs and dispatches end-call callback', () async {
    var ended = false;
    final dispatcher = EndCallDispatcher()
      ..attach(() async {
        ended = true;
      });
    final tool = EndConversationTool(dispatcher);

    expect(tool.requiresConfirmation, isFalse);
    final res = await tool.execute(
      const ToolInvocation(
        callId: 'end-1',
        toolName: 'end_conversation',
        args: {},
        stepNumber: 1,
      ),
      AgentContext(
        now: DateTime.now,
        permissionCoordinator: PermissionCoordinator(_TestNativeToolBridge()),
        cancellationToken: CancellationToken(),
      ),
    );
    expect(res.ok, isTrue);
    expect(ended, isTrue);
  });

  test('WebSearchTool merges free public search sources without paid APIs', () async {
    final tool = WebSearchTool(
      httpGet: (uri) async {
        if (uri.host == 'api.duckduckgo.com') {
          return '{"Heading":"Islamabad","AbstractText":"Islamabad is the capital city of Pakistan.","AbstractSource":"Wikipedia","AbstractURL":"https://en.wikipedia.org/wiki/Islamabad"}';
        }
        return null;
      },
    );

    expect(tool.requiresConfirmation, isFalse);
    final res = await tool.execute(
      const ToolInvocation(
        callId: 'search-1',
        toolName: 'web_search',
        args: {'query': 'Islamabad'},
        stepNumber: 1,
      ),
      AgentContext(
        now: DateTime.now,
        permissionCoordinator: PermissionCoordinator(_TestNativeToolBridge()),
        cancellationToken: CancellationToken(),
      ),
    );
    expect(res.ok, isTrue);
    expect(res.data['count'], 1);
  });

  test('WebSearchTool returns SEARCH_UNAVAILABLE when all providers are unreachable', () async {
    final tool = WebSearchTool(httpGet: (_) async => null);
    final res = await tool.execute(
      const ToolInvocation(
        callId: 'search-offline',
        toolName: 'web_search',
        args: {'query': 'latest news'},
        stepNumber: 1,
      ),
      AgentContext(
        now: DateTime.now,
        permissionCoordinator: PermissionCoordinator(_TestNativeToolBridge()),
        cancellationToken: CancellationToken(),
      ),
    );
    expect(res.ok, isFalse);
    expect(res.errorCode, 'SEARCH_UNAVAILABLE');
    expect(res.retryable, isTrue);
  });

  test('ConversationRepository persists and restores tool-calling history per turn', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = ConversationRepository(db);
    final now = DateTime(2026, 12, 10, 2, 0);

    final convId = await repo.startConversation(
      startedAt: now,
      personaId: 'assistant',
      personaName: 'Personal Assistant',
      voiceId: 'ursa',
      voiceName: 'Ursa',
      language: 'English (US)',
    );

    final action = AgentActionRecord(
      callId: 'call-99',
      toolName: 'create_reminder',
      displayName: 'Fajr Prayer',
      status: AgentActionStatus.succeeded,
      summary: 'Reminder set · 2026-12-10 5:31 AM',
      timestamp: now,
    );

    final msgId = await repo.appendMessage(
      conversationId: convId,
      speaker: Speaker.assistant,
      content: '',
      timestamp: now,
      sequence: 0,
      actions: [action],
    );

    await repo.updateMessageContent(
      messageId: msgId,
      content: 'Your Fajr reminder is all set.',
      actions: [action],
    );

    final rows = await repo.messagesFor(convId);
    final entries = toTranscriptEntries(rows);
    expect(entries, hasLength(1));
    expect(entries.single.text, 'Your Fajr reminder is all set.');
    expect(entries.single.actions, hasLength(1));
    expect(entries.single.actions.single.callId, 'call-99');
    expect(entries.single.actions.single.summary, 'Reminder set · 2026-12-10 5:31 AM');
  });
}
