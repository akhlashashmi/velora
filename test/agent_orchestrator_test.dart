import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:velora/agent/core/agent_orchestrator.dart';
import 'package:velora/agent/core/agent_tool.dart';
import 'package:velora/agent/core/permission_coordinator.dart';
import 'package:velora/agent/core/tool_registry.dart';

class _FakeBridge implements NativeToolBridge {
  @override
  bool get isSupported => true;

  @override
  Future<void> cancelReminderAlarm(int reminderId) async {}

  @override
  Future<ToolPermissionStatus> getPermissionsStatus() async =>
      const ToolPermissionStatus(
        supported: true,
        notificationsGranted: true,
        exactAlarmsGranted: true,
        clockAppAvailable: true,
      );

  @override
  Future<SystemAlarmLaunchResult> openSystemAlarms() async =>
      const SystemAlarmLaunchResult(
        ok: true,
        launchedClockUi: true,
        message: 'ok',
      );

  @override
  Future<bool> requestExactAlarmPermission() async => true;

  @override
  Future<bool> requestNotificationPermission() async => true;

  @override
  Future<bool> scheduleReminderAlarm({
    required int reminderId,
    required String title,
    required String notes,
    required int triggerAtMillis,
    required String repeatRule,
  }) async =>
      true;

  @override
  Future<SystemAlarmLaunchResult> setSystemAlarm({
    required int hour,
    required int minute,
    String? label,
    List<int>? days,
    bool skipUi = false,
  }) async =>
      const SystemAlarmLaunchResult(
        ok: true,
        launchedClockUi: true,
        message: 'ok',
      );

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> sendTestNotification() async => true;

  @override
  Future<bool> scheduleTestReminder({int delaySeconds = 10}) async => true;

  @override
  Future<void> syncScheduledReminders(
    List<Map<String, dynamic>> reminders,
  ) async {}

  @override
  Future<List<Map<String, dynamic>>> drainPendingReminderEvents() async =>
      const [];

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

class _EchoTool extends AgentTool {
  int executions = 0;

  @override
  String get name => 'echo_value';
  @override
  String get displayName => 'Echo';
  @override
  String get category => 'test';
  @override
  String get description => 'Echoes bounded integer and label.';
  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.readOnly;
  @override
  Map<String, ToolParamSpec> get parameters => const {
        'count': ToolParamSpec(
          type: 'integer',
          required: true,
          minInt: 1,
          maxInt: 10,
          description: 'Integer 1..10',
        ),
        'label': ToolParamSpec(
          type: 'string',
          required: true,
          description: 'Non-empty string',
        ),
      };

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    executions++;
    return ToolResult.success(
      data: {
        'count': invocation.args['count'],
        'label': invocation.args['label'],
      },
      uiCardTitle: 'Echo ${invocation.args['label']}',
    );
  }
}

class _SlowTool extends AgentTool {
  _SlowTool(this.delay, {Duration? customTimeout})
      : _timeout = customTimeout ?? const Duration(milliseconds: 50);

  final Duration delay;
  final Duration _timeout;
  bool cancelledObserved = false;

  @override
  String get name => 'slow_tool';
  @override
  String get displayName => 'Slow Tool';
  @override
  String get category => 'test';
  @override
  String get description => 'Simulates slow work.';
  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.readOnly;
  @override
  Duration get timeout => _timeout;
  @override
  Map<String, ToolParamSpec> get parameters => const {};

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final completer = Completer<ToolResult>();
    context.cancellationToken.addListener(() {
      cancelledObserved = true;
      if (!completer.isCompleted) {
        completer.complete(
          ToolResult.error(errorCode: 'CANCELLED', message: 'Cancelled'),
        );
      }
    });
    Timer(delay, () {
      if (!completer.isCompleted) {
        completer.complete(ToolResult.success(data: {'done': true}));
      }
    });
    return completer.future;
  }
}

class _FlakyTransientTool extends AgentTool {
  int attempts = 0;

  @override
  String get name => 'flaky_search';
  @override
  String get displayName => 'Flaky Search';
  @override
  String get category => 'test';
  @override
  String get description => 'Fails once with SEARCH_UNAVAILABLE then succeeds.';
  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.readOnly;
  @override
  Map<String, ToolParamSpec> get parameters => const {};

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    attempts++;
    if (attempts == 1) {
      return ToolResult.error(
        errorCode: 'SEARCH_UNAVAILABLE',
        retryable: true,
        message: 'Temporary network blip.',
      );
    }
    return ToolResult.success(
      data: {'recovered': true},
      userMessage: 'Search recovered.',
    );
  }
}

class _MutatingTool extends AgentTool {
  int executions = 0;
  final Set<String> failTitles;

  _MutatingTool({this.failTitles = const {}});

  @override
  String get name => 'mutate_item';
  @override
  String get displayName => 'Mutate Item';
  @override
  String get category => 'test';
  @override
  String get description => 'Mutates local state.';
  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.localMutation;
  @override
  Map<String, ToolParamSpec> get parameters => const {
        'title': ToolParamSpec(
          type: 'string',
          required: true,
          description: 'Item title',
        ),
      };

  @override
  ToolConfirmationPreview buildConfirmationPreview(Map<String, dynamic> args) {
    final title = args['title'] as String;
    return ToolConfirmationPreview(
      title: title,
      subtitle: 'Mutate $title',
      summary: 'Create item "$title"',
    );
  }

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    executions++;
    final title = invocation.args['title'] as String;
    if (failTitles.contains(title)) {
      return ToolResult.error(
        errorCode: 'WRITE_FAILED',
        message: 'Failed to create $title.',
      );
    }
    return ToolResult.success(
      data: {'title': title},
      userMessage: 'Created $title.',
      uiCardTitle: 'Created $title',
    );
  }
}

void main() {
  test('validates arguments, executes parallel calls, and deduplicates callId', () async {
    final echo = _EchoTool();
    final registry = ToolRegistry()..register(echo);
    final sentBatches = <List<Map<String, dynamic>>>[];

    final orch = AgentOrchestrator(
      registry: registry,
      permissionCoordinator: PermissionCoordinator(_FakeBridge()),
      sendResponses: (batch) {
        sentBatches.add(batch);
        return true;
      },
    );
    addTearDown(orch.dispose);

    // Invalid bounds should return recoverable INVALID_ARGS without invoking execute().
    await orch.handleToolCalls([
      const LiveToolCall(
        id: 'bad-1',
        name: 'echo_value',
        args: {'count': 99, 'label': 'hi'},
      ),
      const LiveToolCall(
        id: 'good-1',
        name: 'echo_value',
        args: {'count': 3, 'label': 'hello'},
      ),
    ]);

    expect(echo.executions, 1);
    expect(sentBatches, hasLength(1));
    expect(sentBatches[0][0]['response']['errorCode'], 'INVALID_ARGS');
    expect(sentBatches[0][1]['response']['ok'], isTrue);
    expect(sentBatches[0][1]['response']['count'], 3);

    // Replaying good-1 after reconnect must return cached response without re-running execute().
    await orch.handleToolCalls([
      const LiveToolCall(
        id: 'good-1',
        name: 'echo_value',
        args: {'count': 3, 'label': 'hello'},
      ),
    ]);
    expect(echo.executions, 1);
    expect(sentBatches, hasLength(2));
    expect(sentBatches[1][0]['id'], 'good-1');
  });

  test('breaks repeated identical call loops and enforces turn step budget', () async {
    final echo = _EchoTool();
    final registry = ToolRegistry()..register(echo);
    final sentBatches = <List<Map<String, dynamic>>>[];

    final orch = AgentOrchestrator(
      registry: registry,
      permissionCoordinator: PermissionCoordinator(_FakeBridge()),
      maxRepeatedIdenticalCalls: 1,
      sendResponses: (batch) {
        sentBatches.add(batch);
        return true;
      },
    );
    addTearDown(orch.dispose);

    await orch.handleToolCalls([
      const LiveToolCall(
        id: 'c1',
        name: 'echo_value',
        args: {'count': 2, 'label': 'x'},
      ),
    ]);
    await orch.handleToolCalls([
      const LiveToolCall(
        id: 'c2',
        name: 'echo_value',
        args: {'label': 'x', 'count': 2},
      ),
    ]);

    expect(echo.executions, 1);
    expect(sentBatches.last.first['response']['errorCode'], 'LOOP_GUARD_ABORT');
    expect(
      sentBatches.last.first['response']['executionState']['completedInTurnCount'],
      1,
    );

    // Resetting turn budget allows the same call cleanly in the next turn.
    orch.resetTurnBudget();
    await orch.handleToolCalls([
      const LiveToolCall(
        id: 'c3',
        name: 'echo_value',
        args: {'count': 2, 'label': 'x'},
      ),
    ]);
    expect(echo.executions, 2);
  });

  test('toolCallCancellation aborts in-flight work and suppresses response', () async {
    final slow = _SlowTool(
      const Duration(seconds: 2),
      customTimeout: const Duration(seconds: 5),
    );
    final registry = ToolRegistry()..register(slow);
    final sentBatches = <List<Map<String, dynamic>>>[];

    final orch = AgentOrchestrator(
      registry: registry,
      permissionCoordinator: PermissionCoordinator(_FakeBridge()),
      sendResponses: (batch) {
        sentBatches.add(batch);
        return true;
      },
    );
    addTearDown(orch.dispose);

    final pending = orch.handleToolCalls([
      const LiveToolCall(id: 'slow-1', name: 'slow_tool', args: {}),
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(orch.hasInFlightTools, isTrue);

    orch.cancelCalls(['slow-1']);
    await pending;

    expect(slow.cancelledObserved, isTrue);
    expect(sentBatches, isEmpty);
    expect(orch.actions.single.status, AgentActionStatus.cancelled);
  });

  test('times out hung tools cleanly and queues unsent responses until reconnect', () async {
    final slow = _SlowTool(
      const Duration(milliseconds: 300),
      customTimeout: const Duration(milliseconds: 30),
    );
    final echo = _EchoTool();
    final registry = ToolRegistry()..registerAll([slow, echo]);
    var socketReady = true;
    final sentBatches = <List<Map<String, dynamic>>>[];

    final orch = AgentOrchestrator(
      registry: registry,
      permissionCoordinator: PermissionCoordinator(_FakeBridge()),
      maxAutoRetries: 0,
      sendResponses: (batch) {
        if (!socketReady) return false;
        sentBatches.add(batch);
        return true;
      },
    );
    addTearDown(orch.dispose);

    await orch.handleToolCalls([
      const LiveToolCall(id: 'to-1', name: 'slow_tool', args: {}),
    ]);
    expect(sentBatches.single.single['response']['errorCode'], 'TIMEOUT');

    socketReady = false;
    await orch.handleToolCalls([
      const LiveToolCall(
        id: 'q-1',
        name: 'echo_value',
        args: {'count': 1, 'label': 'queued'},
      ),
    ]);
    expect(sentBatches, hasLength(1));

    socketReady = true;
    orch.flushPendingResponses();
    expect(sentBatches, hasLength(2));
    expect(sentBatches.last.single['id'], 'q-1');
  });

  test('gates mutating tools behind AWAITING_CONFIRMATION and executes only after confirm', () async {
    final mut = _MutatingTool();
    final registry = ToolRegistry()..register(mut);
    final sentBatches = <List<Map<String, dynamic>>>[];

    final orch = AgentOrchestrator(
      registry: registry,
      permissionCoordinator: PermissionCoordinator(_FakeBridge()),
      sendResponses: (batch) {
        sentBatches.add(batch);
        return true;
      },
    );
    addTearDown(orch.dispose);

    // 1. Initial call stages confirmation without executing side effect.
    await orch.handleToolCalls([
      const LiveToolCall(
        id: 'm1',
        name: 'mutate_item',
        args: {'title': 'Pay bill'},
      ),
    ]);

    expect(mut.executions, 0);
    expect(orch.hasPendingConfirmations, isTrue);
    expect(orch.actions.single.status, AgentActionStatus.awaitingConfirmation);
    final resp = sentBatches.single.single['response'] as Map<String, dynamic>;
    expect(resp['ok'], isFalse);
    expect(resp['status'], 'AWAITING_CONFIRMATION');
    final confId = resp['confirmationId'] as String;

    // 2. Voice confirmation via confirm_pending_action executes the staged tool.
    await orch.handleToolCalls([
      LiveToolCall(
        id: 'm2',
        name: AgentOrchestrator.confirmToolName,
        args: {'confirmationId': confId},
      ),
    ]);

    expect(mut.executions, 1);
    expect(orch.hasPendingConfirmations, isFalse);
    expect(orch.actions.single.status, AgentActionStatus.succeeded);
    expect(sentBatches.last.single['response']['ok'], isTrue);
  });

  test('executes 12-item parallel batch via confirmAll without false LOOP_GUARD_ABORT', () async {
    final mut = _MutatingTool();
    final registry = ToolRegistry()..register(mut);
    final sentBatches = <List<Map<String, dynamic>>>[];

    final orch = AgentOrchestrator(
      registry: registry,
      permissionCoordinator: PermissionCoordinator(_FakeBridge()),
      sendResponses: (batch) {
        sentBatches.add(batch);
        return true;
      },
    );
    addTearDown(orch.dispose);

    // Stage 12 distinct mutating actions in one parallel batch.
    final stageCalls = [
      for (var i = 1; i <= 12; i++)
        LiveToolCall(
          id: 'batch-$i',
          name: 'mutate_item',
          args: {'title': 'Reminder #$i'},
        ),
    ];
    await orch.handleToolCalls(stageCalls);

    expect(mut.executions, 0);
    expect(orch.pendingConfirmationCount, 12);
    expect(sentBatches.single, hasLength(12));
    for (final item in sentBatches.single) {
      expect(item['response']['status'], 'AWAITING_CONFIRMATION');
    }

    // Confirm all 12 in one shot.
    await orch.handleToolCalls([
      const LiveToolCall(
        id: 'confirm-all-1',
        name: AgentOrchestrator.confirmToolName,
        args: {'confirmAll': true},
      ),
    ]);

    expect(mut.executions, 12);
    expect(orch.hasPendingConfirmations, isFalse);
    final batchResp = sentBatches.last.single['response'] as Map<String, dynamic>;
    expect(batchResp['ok'], isTrue);
    expect(batchResp['succeededCount'], 12);
    expect(batchResp['failedCount'], 0);
    expect(batchResp['executionState']['completedInTurnCount'], 12);
    expect(batchResp['executionState']['pendingConfirmationCount'], 0);
  });

  test('deduplicates identical staged confirmations and reports partial batch failures accurately', () async {
    final mut = _MutatingTool(failTitles: const {'Bad Item'});
    final registry = ToolRegistry()..register(mut);
    final sentBatches = <List<Map<String, dynamic>>>[];

    final orch = AgentOrchestrator(
      registry: registry,
      permissionCoordinator: PermissionCoordinator(_FakeBridge()),
      sendResponses: (batch) {
        sentBatches.add(batch);
        return true;
      },
    );
    addTearDown(orch.dispose);

    // Stage 'Good Item' twice + 'Bad Item' once.
    await orch.handleToolCalls([
      const LiveToolCall(
        id: 'd1',
        name: 'mutate_item',
        args: {'title': 'Good Item'},
      ),
      const LiveToolCall(
        id: 'd2',
        name: 'mutate_item',
        args: {'title': 'Bad Item'},
      ),
    ]);
    await orch.handleToolCalls([
      const LiveToolCall(
        id: 'd3',
        name: 'mutate_item',
        args: {'title': 'Good Item'},
      ),
    ]);

    // Duplicate staging must return existing confirmationId without adding a 3rd card.
    expect(orch.pendingConfirmationCount, 2);
    expect(sentBatches.last.single['response']['alreadyStaged'], isTrue);

    // Execute all pending items: 1 succeeds, 1 fails.
    await orch.handleToolCalls([
      const LiveToolCall(
        id: 'c-all',
        name: AgentOrchestrator.confirmToolName,
        args: {'confirmAll': true},
      ),
    ]);

    final resp = sentBatches.last.single['response'] as Map<String, dynamic>;
    expect(resp['ok'], isFalse);
    expect(resp['succeededCount'], 1);
    expect(resp['failedCount'], 1);
    expect(resp['executionState']['completedInTurnCount'], 1);
    expect(resp['executionState']['failedInTurnCount'], 1);
  });

  test('auto-retries transient retryable tool failures once before surfacing error', () async {
    final flaky = _FlakyTransientTool();
    final registry = ToolRegistry()..register(flaky);
    final sentBatches = <List<Map<String, dynamic>>>[];

    final orch = AgentOrchestrator(
      registry: registry,
      permissionCoordinator: PermissionCoordinator(_FakeBridge()),
      retryBackoff: Duration.zero,
      sendResponses: (batch) {
        sentBatches.add(batch);
        return true;
      },
    );
    addTearDown(orch.dispose);

    await orch.handleToolCalls([
      const LiveToolCall(id: 'f1', name: 'flaky_search', args: {}),
    ]);

    expect(flaky.attempts, 2);
    expect(sentBatches.single.single['response']['ok'], isTrue);
    expect(sentBatches.single.single['response']['recovered'], isTrue);
  });

  test('UI tap cancellation resolves staged confirmation without executing tool', () async {
    final mut = _MutatingTool();
    final registry = ToolRegistry()..register(mut);
    final sentBatches = <List<Map<String, dynamic>>>[];

    final orch = AgentOrchestrator(
      registry: registry,
      permissionCoordinator: PermissionCoordinator(_FakeBridge()),
      sendResponses: (batch) {
        sentBatches.add(batch);
        return true;
      },
    );
    addTearDown(orch.dispose);

    await orch.handleToolCalls([
      const LiveToolCall(
        id: 'm3',
        name: 'mutate_item',
        args: {'title': 'Random reminder'},
      ),
    ]);

    final confId =
        (sentBatches.single.single['response'] as Map<String, dynamic>)['confirmationId']
            as String;
    final res = await orch.resolveConfirmationFromUi(confId, approved: false);
    expect(res?.ok, isTrue);
    expect(mut.executions, 0);
    expect(orch.actions.single.status, AgentActionStatus.cancelled);
  });
}
