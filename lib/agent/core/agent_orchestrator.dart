import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import '../../services/app_logger.dart';
import 'agent_tool.dart';
import 'permission_coordinator.dart';
import 'schema_validator.dart';
import 'tool_registry.dart';

enum AgentActionStatus {
  running,
  succeeded,
  failed,
  permissionRequired,
  cancelled,
}

/// Immutable UI & audit record for an executed (or in-flight) agent action.
class AgentActionRecord {
  final String callId;
  final String toolName;
  final String displayName;
  final AgentActionStatus status;
  final String summary;
  final String? errorCode;
  final String? requiredActionType;
  final String? requiredActionLabel;
  final DateTime timestamp;

  const AgentActionRecord({
    required this.callId,
    required this.toolName,
    required this.displayName,
    required this.status,
    required this.summary,
    this.errorCode,
    this.requiredActionType,
    this.requiredActionLabel,
    required this.timestamp,
  });

  AgentActionRecord copyWith({
    AgentActionStatus? status,
    String? summary,
    String? errorCode,
    String? requiredActionType,
    String? requiredActionLabel,
  }) {
    return AgentActionRecord(
      callId: callId,
      toolName: toolName,
      displayName: displayName,
      status: status ?? this.status,
      summary: summary ?? this.summary,
      errorCode: errorCode ?? this.errorCode,
      requiredActionType: requiredActionType ?? this.requiredActionType,
      requiredActionLabel: requiredActionLabel ?? this.requiredActionLabel,
      timestamp: timestamp,
    );
  }
}

class LiveToolCall {
  final String id;
  final String name;
  final Map<String, dynamic> args;

  const LiveToolCall({
    required this.id,
    required this.name,
    required this.args,
  });

  factory LiveToolCall.fromJson(Map<dynamic, dynamic> json) {
    final rawArgs = json['args'];
    return LiveToolCall(
      id: (json['id'] as String?)?.trim() ?? '',
      name: (json['name'] as String?)?.trim() ?? '',
      args: rawArgs is Map
          ? Map<String, dynamic>.from(rawArgs)
          : <String, dynamic>{},
    );
  }
}

/// Bounded ReAct execution engine for Gemini Live `toolCall` batches.
///
/// Enforces:
/// - JSON Schema argument validation before side effects
/// - Cooperative cancellation (`toolCallCancellation` & user barge-in)
/// - `callId` idempotency cache across WebSocket `sessionResumption` reconnects
/// - Per-turn step budget and identical-call loop breaking
/// - Per-tool execution timeouts
class AgentOrchestrator {
  AgentOrchestrator({
    required this.registry,
    required this.permissionCoordinator,
    required this.sendResponses,
    DateTime Function()? clock,
    this.maxStepsPerTurn = 8,
    this.maxRepeatedIdenticalCalls = 2,
    this.maxCachedCallIds = 100,
    this.conversationId,
    this.personaId = 'assistant',
  }) : _clock = clock ?? DateTime.now;

  final ToolRegistry registry;
  final PermissionCoordinator permissionCoordinator;
  final bool Function(List<Map<String, dynamic>> functionResponses)
      sendResponses;
  final DateTime Function() _clock;
  final int maxStepsPerTurn;
  final int maxRepeatedIdenticalCalls;
  final int maxCachedCallIds;
  final int? conversationId;
  final String personaId;

  final Map<String, CancellationToken> _inFlight = {};
  final LinkedHashMap<String, Map<String, dynamic>> _completedCache =
      LinkedHashMap();
  final Map<String, int> _turnCallSignatures = {};
  final List<Map<String, dynamic>> _unsentResponses = [];
  final List<AgentActionRecord> _actions = [];

  final StreamController<List<AgentActionRecord>> _actionsController =
      StreamController<List<AgentActionRecord>>.broadcast();
  final StreamController<bool> _thinkingController =
      StreamController<bool>.broadcast();

  int _turnSteps = 0;
  bool _disposed = false;

  Stream<List<AgentActionRecord>> get actionsStream =>
      _actionsController.stream;
  Stream<bool> get thinkingStream => _thinkingController.stream;
  List<AgentActionRecord> get actions => List.unmodifiable(_actions);
  bool get hasInFlightTools => _inFlight.isNotEmpty;

  /// Resets per-turn loop budgets when a conversation turn completes cleanly.
  void resetTurnBudget() {
    _turnSteps = 0;
    _turnCallSignatures.clear();
  }

  /// Flushes any responses queued while WebSocket was reconnecting.
  void flushPendingResponses() {
    if (_disposed || _unsentResponses.isEmpty) return;
    final batch = List<Map<String, dynamic>>.from(_unsentResponses);
    if (sendResponses(batch)) {
      _unsentResponses.clear();
    }
  }

  /// Cancels specific in-flight calls signaled by `toolCallCancellation`.
  void cancelCalls(List<String> callIds) {
    for (final id in callIds) {
      final token = _inFlight.remove(id);
      if (token != null) {
        token.cancel();
        _updateAction(
          id,
          status: AgentActionStatus.cancelled,
          summary: 'Cancelled',
        );
      }
      _unsentResponses.removeWhere((r) => r['id'] == id);
    }
    _emitThinkingState();
  }

  /// Aborts all active tool calls (e.g., on user barge-in or call disconnect).
  void cancelAllInFlight() {
    if (_inFlight.isEmpty) return;
    cancelCalls(List<String>.from(_inFlight.keys));
  }

  /// Processes a batch of parallel `functionCalls` from Gemini Live.
  Future<void> handleToolCalls(List<LiveToolCall> calls) async {
    if (_disposed || calls.isEmpty) return;

    final futures = <Future<Map<String, dynamic>?>>[];
    for (final call in calls) {
      futures.add(_executeSingle(call));
    }

    final results = await Future.wait(futures);
    if (_disposed) return;

    final outgoing = <Map<String, dynamic>>[
      for (final item in results) ?item,
    ];
    if (outgoing.isEmpty) return;

    if (!sendResponses(outgoing)) {
      _unsentResponses.addAll(outgoing);
      AppLogger.log(
        'AgentOrchestrator',
        'Queued ${outgoing.length} tool response(s) pending socket reconnect.',
      );
    }
  }

  Future<Map<String, dynamic>?> _executeSingle(LiveToolCall call) async {
    if (call.id.isEmpty) return null;

    // 1. Idempotency check across reconnects / replay.
    final cached = _completedCache[call.id];
    if (cached != null) {
      AppLogger.log(
        'AgentOrchestrator',
        'Returning cached idempotent result for callId=${call.id}',
      );
      return cached;
    }

    // Ignore if already running under same callId.
    if (_inFlight.containsKey(call.id)) return null;

    final tool = registry.get(call.name);
    final displayName = tool?.displayName ?? call.name;

    // 2. Unknown tool guard.
    if (tool == null) {
      return _finalizeResponse(
        call,
        displayName: displayName,
        result: ToolResult.error(
          errorCode: 'UNKNOWN_TOOL',
          message: 'Tool "${call.name}" is not available.',
        ),
        recordAction: true,
      );
    }

    // 3. Per-turn max steps & repeat-call loop breaker.
    _turnSteps++;
    final signature = '${call.name}:${_canonicalJson(call.args)}';
    final repeatCount = (_turnCallSignatures[signature] ?? 0) + 1;
    _turnCallSignatures[signature] = repeatCount;

    if (_turnSteps > maxStepsPerTurn ||
        repeatCount > maxRepeatedIdenticalCalls) {
      AppLogger.log(
        'AgentOrchestrator',
        'Loop guard triggered for ${call.name} (steps=$_turnSteps, repeats=$repeatCount)',
        isError: true,
      );
      return _finalizeResponse(
        call,
        displayName: displayName,
        result: ToolResult.error(
          errorCode: 'LOOP_GUARD_ABORT',
          retryable: false,
          message:
              'Execution paused to prevent a repeated loop. Summarize the current state or ask the user how to proceed.',
        ),
        recordAction: true,
      );
    }

    // 4. Schema validation BEFORE starting side effects or UI cards.
    final validated = SchemaValidator.validate(tool.parameters, call.args);
    if (validated.error != null) {
      AppLogger.log(
        'AgentOrchestrator',
        'Schema validation failed for ${call.name}: ${validated.error!.userMessage}',
        isError: true,
      );
      return _finalizeResponse(
        call,
        displayName: displayName,
        result: validated.error!,
        recordAction: false,
      );
    }

    final token = CancellationToken();
    _inFlight[call.id] = token;
    _addAction(
      AgentActionRecord(
        callId: call.id,
        toolName: call.name,
        displayName: displayName,
        status: AgentActionStatus.running,
        summary: 'Running $displayName…',
        timestamp: _clock(),
      ),
    );
    _emitThinkingState();

    try {
      final ctx = AgentContext(
        now: _clock,
        cancellationToken: token,
        permissionCoordinator: permissionCoordinator,
        conversationId: conversationId,
        personaId: personaId,
      );

      final result = await tool
          .execute(
            ToolInvocation(
              callId: call.id,
              toolName: call.name,
              args: validated.args!,
              stepNumber: _turnSteps,
            ),
            ctx,
          )
          .timeout(tool.timeout);

      if (token.isCancelled || _disposed) {
        return null;
      }

      return _finalizeResponse(
        call,
        displayName: displayName,
        result: result,
        recordAction: true,
        existingAction: true,
      );
    } on TimeoutException {
      if (token.isCancelled || _disposed) return null;
      return _finalizeResponse(
        call,
        displayName: displayName,
        result: ToolResult.error(
          errorCode: 'TIMEOUT',
          retryable: true,
          message: '$displayName timed out. You can ask to try again.',
        ),
        recordAction: true,
        existingAction: true,
      );
    } catch (e) {
      if (token.isCancelled || _disposed) return null;
      AppLogger.log(
        'AgentOrchestrator',
        'Unhandled tool failure in ${call.name}: $e',
        isError: true,
      );
      return _finalizeResponse(
        call,
        displayName: displayName,
        result: ToolResult.error(
          errorCode: 'EXECUTION_ERROR',
          message: '$displayName encountered an unexpected error: $e',
        ),
        recordAction: true,
        existingAction: true,
      );
    } finally {
      _inFlight.remove(call.id);
      _emitThinkingState();
    }
  }

  Map<String, dynamic> _finalizeResponse(
    LiveToolCall call, {
    required String displayName,
    required ToolResult result,
    required bool recordAction,
    bool existingAction = false,
  }) {
    final wire = <String, dynamic>{
      'id': call.id,
      'name': call.name,
      'response': result.toResponsePayload(),
    };
    _cacheResponse(call.id, wire);

    if (recordAction) {
      final status = result.ok
          ? AgentActionStatus.succeeded
          : (result.requiredActionType != null
              ? AgentActionStatus.permissionRequired
              : AgentActionStatus.failed);
      final summary = result.uiCardSubtitle ??
          result.uiCardTitle ??
          result.userMessage ??
          (result.ok ? '$displayName complete' : '$displayName failed');
      if (existingAction) {
        _updateAction(
          call.id,
          status: status,
          summary: summary,
          errorCode: result.errorCode,
          requiredActionType: result.requiredActionType,
          requiredActionLabel: result.requiredActionLabel,
        );
      } else {
        _addAction(
          AgentActionRecord(
            callId: call.id,
            toolName: call.name,
            displayName: displayName,
            status: status,
            summary: summary,
            errorCode: result.errorCode,
            requiredActionType: result.requiredActionType,
            requiredActionLabel: result.requiredActionLabel,
            timestamp: _clock(),
          ),
        );
      }
    }

    return wire;
  }

  void _cacheResponse(String callId, Map<String, dynamic> response) {
    if (_completedCache.length >= maxCachedCallIds) {
      _completedCache.remove(_completedCache.keys.first);
    }
    _completedCache[callId] = response;
  }

  void _addAction(AgentActionRecord record) {
    _actions.add(record);
    if (!_disposed) _actionsController.add(List.unmodifiable(_actions));
  }

  void _updateAction(
    String callId, {
    required AgentActionStatus status,
    required String summary,
    String? errorCode,
    String? requiredActionType,
    String? requiredActionLabel,
  }) {
    final index = _actions.indexWhere((a) => a.callId == callId);
    if (index == -1) return;
    _actions[index] = _actions[index].copyWith(
      status: status,
      summary: summary,
      errorCode: errorCode,
      requiredActionType: requiredActionType,
      requiredActionLabel: requiredActionLabel,
    );
    if (!_disposed) _actionsController.add(List.unmodifiable(_actions));
  }

  void _emitThinkingState() {
    if (!_disposed) _thinkingController.add(_inFlight.isNotEmpty);
  }

  String _canonicalJson(Map<String, dynamic> map) {
    final sorted = <String, dynamic>{
      for (final key in map.keys.toList()..sort())
        key: map[key] is Map
            ? _canonicalMap(Map<String, dynamic>.from(map[key] as Map))
            : map[key],
    };
    return jsonEncode(sorted);
  }

  Map<String, dynamic> _canonicalMap(Map<String, dynamic> map) {
    return <String, dynamic>{
      for (final key in map.keys.toList()..sort())
        key: map[key] is Map
            ? _canonicalMap(Map<String, dynamic>.from(map[key] as Map))
            : map[key],
    };
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    cancelAllInFlight();
    _actionsController.close();
    _thinkingController.close();
  }
}
