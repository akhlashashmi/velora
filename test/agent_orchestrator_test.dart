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
      const SystemAlarmLaunchResult(ok: true, launchedClockUi: true, message: 'ok');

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
  }) async => true;

  @override
  Future<SystemAlarmLaunchResult> setSystemAlarm({
    required int hour,
    required int minute,
    String? label,
    List<int>? days,
    bool skipUi = false,
  }) async => const SystemAlarmLaunchResult(ok: true, launchedClockUi: true, message: 'ok');

  @override
  Future<void> syncScheduledReminders(List<Map<String, dynamic>> reminders) async {}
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
      data: {'count': invocation.args['count'], 'label': invocation.args['label']},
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
      const LiveToolCall(id: 'c1', name: 'echo_value', args: {'count': 2, 'label': 'x'}),
    ]);
    await orch.handleToolCalls([
      const LiveToolCall(id: 'c2', name: 'echo_value', args: {'label': 'x', 'count': 2}),
    ]);

    expect(echo.executions, 1);
    expect(sentBatches.last.first['response']['errorCode'], 'LOOP_GUARD_ABORT');

    // Resetting turn budget allows the same call cleanly in the next turn.
    orch.resetTurnBudget();
    await orch.handleToolCalls([
      const LiveToolCall(id: 'c3', name: 'echo_value', args: {'count': 2, 'label': 'x'}),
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
      const LiveToolCall(id: 'q-1', name: 'echo_value', args: {'count': 1, 'label': 'queued'}),
    ]);
    expect(sentBatches, hasLength(1));

    socketReady = true;
    orch.flushPendingResponses();
    expect(sentBatches, hasLength(2));
    expect(sentBatches.last.single['id'], 'q-1');
  });
}
