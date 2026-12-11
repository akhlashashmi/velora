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
  awaitingConfirmation,
  succeeded,
  failed,
  permissionRequired,
  cancelled,
}

/// Immutable UI & audit record for an executed (or in-flight / pending) agent action.
class AgentActionRecord {
  final String callId;
  final String toolName;
  final String displayName;
  final AgentActionStatus status;
  final String summary;
  final String? errorCode;
  final String? requiredActionType;
  final String? requiredActionLabel;
  final String? confirmationId;
  final bool isReadOnly;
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
    this.confirmationId,
    this.isReadOnly = false,
    required this.timestamp,
  });

  AgentActionRecord copyWith({
    AgentActionStatus? status,
    String? summary,
    String? errorCode,
    String? requiredActionType,
    String? requiredActionLabel,
    String? confirmationId,
    bool clearConfirmationId = false,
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
      confirmationId: clearConfirmationId
          ? null
          : (confirmationId ?? this.confirmationId),
      isReadOnly: isReadOnly,
      timestamp: timestamp,
    );
  }

  Map<String, dynamic> toJson() => {
        'callId': callId,
        'toolName': toolName,
        'displayName': displayName,
        'status': status.name,
        'summary': summary,
        if (errorCode != null) 'errorCode': errorCode,
        if (requiredActionType != null) 'requiredActionType': requiredActionType,
        if (requiredActionLabel != null)
          'requiredActionLabel': requiredActionLabel,
        'isReadOnly': isReadOnly,
        'timestamp': timestamp.toIso8601String(),
      };

  factory AgentActionRecord.fromJson(Map<String, dynamic> json) {
    final rawStatus = json['status'] as String?;
    final status = AgentActionStatus.values.firstWhere(
      (s) => s.name == rawStatus,
      orElse: () => AgentActionStatus.succeeded,
    );
    return AgentActionRecord(
      callId: (json['callId'] as String?) ?? '',
      toolName: (json['toolName'] as String?) ?? '',
      displayName: (json['displayName'] as String?) ?? '',
      status: status == AgentActionStatus.running ||
              status == AgentActionStatus.awaitingConfirmation
          ? AgentActionStatus.cancelled
          : status,
      summary: (json['summary'] as String?) ?? '',
      errorCode: json['errorCode'] as String?,
      requiredActionType: json['requiredActionType'] as String?,
      requiredActionLabel: json['requiredActionLabel'] as String?,
      isReadOnly: json['isReadOnly'] == true,
      timestamp: DateTime.tryParse((json['timestamp'] as String?) ?? '') ??
          DateTime.now(),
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

class _PendingConfirmation {
  final String confirmationId;
  final String actionCallId;
  final String signature;
  final AgentTool tool;
  final Map<String, dynamic> validatedArgs;
  final ToolConfirmationPreview preview;

  const _PendingConfirmation({
    required this.confirmationId,
    required this.actionCallId,
    required this.signature,
    required this.tool,
    required this.validatedArgs,
    required this.preview,
  });
}

class _InFlightEntry {
  final CancellationToken token;
  final bool isReadOnly;

  const _InFlightEntry(this.token, {required this.isReadOnly});
}

/// Enterprise-grade bounded ReAct execution engine for Gemini Live `toolCall` batches.
///
/// Enforces:
/// - JSON Schema + semantic preflight validation before side effects
/// - Deterministic confirmation gate for mutating / external tools (single or batch)
/// - Deduplication of identical staged confirmations
/// - Separate round budget (`maxRoundsPerTurn`), distinct call budget (`maxStepsPerTurn`),
///   and identical-signature loop breaking (`maxRepeatedIdenticalCalls`)
/// - Automatic bounded retry for transient retryable tool failures (`TIMEOUT`, `SEARCH_UNAVAILABLE`)
/// - Live structured `executionState` ledger returned to the model so it always knows
///   what succeeded, what failed, and what remains pending without ever restarting from scratch
/// - Cooperative cancellation (`toolCallCancellation` & read-only user barge-in)
/// - `callId` idempotency cache across WebSocket `sessionResumption` reconnects
class AgentOrchestrator {
  static const String confirmToolName = 'confirm_pending_action';
  static const String cancelToolName = 'cancel_pending_action';

  static const Set<String> _autoRetryErrorCodes = {
    'TIMEOUT',
    'SEARCH_UNAVAILABLE',
    'TRANSIENT_ERROR',
  };

  /// Wire declarations for the built-in confirmation meta-tools so the model
  /// can execute or cancel single or batched staged actions after voice confirmation.
  static List<Map<String, dynamic>> get confirmationToolDeclarations => [
        const ToolDeclaration(
          name: confirmToolName,
          description:
              'Executes one or more previously staged actions ONLY AFTER the user explicitly confirms them. '
              'Pass confirmAll=true when the user approves all pending items at once, confirmationIds for a specific subset, '
              'or confirmationId for a single item.',
          behavior: ToolBehavior.blocking,
          parameters: {
            'confirmationId': ToolParamSpec(
              type: 'string',
              required: false,
              description:
                  'A single confirmationId from an AWAITING_CONFIRMATION response.',
            ),
            'confirmationIds': ToolParamSpec(
              type: 'array',
              itemType: 'string',
              required: false,
              description:
                  'List of specific confirmationIds to execute together in one batch.',
            ),
            'confirmAll': ToolParamSpec(
              type: 'boolean',
              required: false,
              description:
                  'Set true to execute all currently staged pending actions in one batch.',
            ),
          },
        ).toGeminiJson(),
        const ToolDeclaration(
          name: cancelToolName,
          description:
              'Cancels one or more previously staged actions when the user declines or wants to change them. '
              'Pass cancelAll=true to cancel all pending items, confirmationIds for a subset, or confirmationId for one item.',
          behavior: ToolBehavior.blocking,
          parameters: {
            'confirmationId': ToolParamSpec(
              type: 'string',
              required: false,
              description:
                  'A single confirmationId from an AWAITING_CONFIRMATION response.',
            ),
            'confirmationIds': ToolParamSpec(
              type: 'array',
              itemType: 'string',
              required: false,
              description:
                  'List of specific confirmationIds to cancel together.',
            ),
            'cancelAll': ToolParamSpec(
              type: 'boolean',
              required: false,
              description:
                  'Set true to cancel all currently staged pending actions.',
            ),
          },
        ).toGeminiJson(),
      ];

  AgentOrchestrator({
    required this.registry,
    required this.permissionCoordinator,
    required this.sendResponses,
    DateTime Function()? clock,
    this.maxStepsPerTurn = 40,
    this.maxRoundsPerTurn = 12,
    this.maxRepeatedIdenticalCalls = 2,
    this.maxCachedCallIds = 200,
    this.maxAutoRetries = 1,
    this.retryBackoff = const Duration(milliseconds: 250),
    this.requireConfirmation = true,
    this.isToolAllowedNow,
    this.shouldRequireConfirmation,
    this.conversationId,
    this.personaId = 'assistant',
  }) : _clock = clock ?? DateTime.now;

  final ToolRegistry registry;
  final PermissionCoordinator permissionCoordinator;
  final bool Function(List<Map<String, dynamic>> functionResponses)
      sendResponses;
  final DateTime Function() _clock;
  final int maxStepsPerTurn;
  final int maxRoundsPerTurn;
  final int maxRepeatedIdenticalCalls;
  final int maxCachedCallIds;
  final int maxAutoRetries;
  final Duration retryBackoff;
  final bool requireConfirmation;
  final bool Function(String toolName)? isToolAllowedNow;
  final bool Function(AgentTool tool)? shouldRequireConfirmation;
  final int? conversationId;
  final String personaId;

  final Map<String, _InFlightEntry> _inFlight = {};
  final LinkedHashMap<String, Map<String, dynamic>> _completedCache =
      LinkedHashMap();
  final LinkedHashMap<String, _PendingConfirmation> _pendingConfirmations =
      LinkedHashMap();
  final Map<String, int> _turnCallSignatures = {};
  final List<Map<String, dynamic>> _turnCompleted = [];
  final List<Map<String, dynamic>> _turnFailed = [];
  final List<Map<String, dynamic>> _unsentResponses = [];
  final List<AgentActionRecord> _actions = [];

  final StreamController<List<AgentActionRecord>> _actionsController =
      StreamController<List<AgentActionRecord>>.broadcast();
  final StreamController<bool> _thinkingController =
      StreamController<bool>.broadcast();

  int _turnSteps = 0;
  int _turnRounds = 0;
  int _confirmationSeq = 0;
  bool _disposed = false;

  Stream<List<AgentActionRecord>> get actionsStream =>
      _actionsController.stream;
  Stream<bool> get thinkingStream => _thinkingController.stream;
  List<AgentActionRecord> get actions => List.unmodifiable(_actions);
  bool get hasInFlightTools => _inFlight.isNotEmpty;
  bool get hasPendingConfirmations => _pendingConfirmations.isNotEmpty;
  int get pendingConfirmationCount => _pendingConfirmations.length;

  /// Resets per-turn loop budgets and ledger when a conversation turn completes cleanly.
  void resetTurnBudget() {
    _turnSteps = 0;
    _turnRounds = 0;
    _turnCallSignatures.clear();
    _turnCompleted.clear();
    _turnFailed.clear();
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
      final entry = _inFlight.remove(id);
      if (entry != null) {
        entry.token.cancel();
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

  /// Aborts active tool calls. When [readOnlyOnly] is true (e.g. user speech
  /// barge-in), confirmed mutating writes are allowed to finish cleanly.
  void cancelAllInFlight({bool readOnlyOnly = false}) {
    if (_inFlight.isEmpty) return;
    final ids = [
      for (final entry in _inFlight.entries)
        if (!readOnlyOnly || entry.value.isReadOnly) entry.key,
    ];
    if (ids.isNotEmpty) cancelCalls(ids);
  }

  /// Resolves a staged confirmation triggered by the user tapping Confirm or
  /// Cancel on an inline UI card. Returns the [ToolResult] if executed.
  Future<ToolResult?> resolveConfirmationFromUi(
    String confirmationId, {
    required bool approved,
  }) async {
    if (_disposed) return null;
    final pending = _pendingConfirmations.remove(confirmationId);
    if (pending == null) return null;

    if (!approved) {
      _updateAction(
        pending.actionCallId,
        status: AgentActionStatus.cancelled,
        summary: 'Cancelled · ${pending.preview.title}',
        clearConfirmationId: true,
      );
      return ToolResult.success(
        data: {'cancelled': true, 'confirmationId': confirmationId},
        userMessage: 'Cancelled ${pending.preview.title}.',
      );
    }

    return _executeConfirmedPending(pending);
  }

  /// Resolves all currently staged confirmations from UI in one batch.
  Future<List<ToolResult>> resolveAllConfirmationsFromUi({
    required bool approved,
  }) async {
    if (_disposed || _pendingConfirmations.isEmpty) return const [];
    final ids = _pendingConfirmations.keys.toList(growable: false);
    final results = <ToolResult>[];
    for (final id in ids) {
      final res = await resolveConfirmationFromUi(id, approved: approved);
      if (res != null) results.add(res);
    }
    return results;
  }

  /// Processes a batch of parallel `functionCalls` from Gemini Live.
  Future<void> handleToolCalls(List<LiveToolCall> calls) async {
    if (_disposed || calls.isEmpty) return;

    // Count non-confirmation rounds so legitimate multi-item confirmation
    // batches never prematurely trip the round ceiling.
    final hasRegularToolCalls = calls.any(
      (c) => c.name != confirmToolName && c.name != cancelToolName,
    );
    if (hasRegularToolCalls) {
      _turnRounds++;
    }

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

    // 2. Built-in confirmation resolution meta-tools (never subject to staging loop guard).
    if (call.name == confirmToolName) {
      return _handleConfirmMetaTool(call);
    }
    if (call.name == cancelToolName) {
      return _handleCancelMetaTool(call);
    }

    final tool = registry.get(call.name);
    final displayName = tool?.displayName ?? call.name;

    // 3. Unknown tool guard.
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

    // 3b. Live runtime enablement guard (blocks tools turned off mid-call).
    if (!tool.alwaysAvailable &&
        isToolAllowedNow != null &&
        !isToolAllowedNow!(tool.name)) {
      return _finalizeResponse(
        call,
        displayName: displayName,
        result: ToolResult.error(
          errorCode: 'TOOL_DISABLED',
          message:
              '${tool.displayName} is currently turned OFF in Velora Agent Tools settings. '
              'Do NOT claim it ran. Let the user know it is disabled and offer to open '
              'the "agent_tools" screen via navigate_to_app_screen so they can enable it.',
        ),
        recordAction: true,
      );
    }

    // 4. Schema validation BEFORE incrementing step budgets or staging confirmations.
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

    // 5. Semantic preflight validation (e.g. reject past timestamps before confirmation).
    final preflightCtx = AgentContext(
      now: _clock,
      cancellationToken: CancellationToken(),
      permissionCoordinator: permissionCoordinator,
      conversationId: conversationId,
      personaId: personaId,
    );
    final preflightError = tool.preflightValidate(validated.args!, preflightCtx);
    if (preflightError != null) {
      return _finalizeResponse(
        call,
        displayName: displayName,
        result: preflightError,
        recordAction: false,
      );
    }

    final signature = '${call.name}:${_canonicalJson(validated.args!)}';

    // 6. Deduplicate identical pending confirmations BEFORE loop checks so
    // re-proposing an already-staged item returns its existing confirmationId cleanly.
    final needsConfirmation = requireConfirmation && (shouldRequireConfirmation?.call(tool) ?? tool.requiresConfirmation);
    if (needsConfirmation) {
      final existingPending = _findPendingBySignature(signature);
      if (existingPending != null) {
        final wire = <String, dynamic>{
          'id': call.id,
          'name': call.name,
          'response': <String, dynamic>{
            'ok': false,
            'status': 'AWAITING_CONFIRMATION',
            'alreadyStaged': true,
            'confirmationId': existingPending.confirmationId,
            'action': existingPending.preview.title,
            'summary': existingPending.preview.summary,
            'executionState': _buildExecutionState(),
            'instruction':
                'This exact action is already staged. Ask the user to confirm once, then call $confirmToolName with confirmAll=true (or the confirmationId). Do not stage it again.',
          },
        };
        _cacheResponse(call.id, wire);
        return wire;
      }
    }

    // 7. Per-turn distinct call budget, round budget, and identical-call loop breaker.
    _turnSteps++;
    final repeatCount = (_turnCallSignatures[signature] ?? 0) + 1;
    _turnCallSignatures[signature] = repeatCount;

    if (_turnRounds > maxRoundsPerTurn ||
        _turnSteps > maxStepsPerTurn ||
        repeatCount > maxRepeatedIdenticalCalls) {
      AppLogger.log(
        'AgentOrchestrator',
        'Loop guard triggered for ${call.name} '
            '(rounds=$_turnRounds/$maxRoundsPerTurn, '
            'steps=$_turnSteps/$maxStepsPerTurn, '
            'repeats=$repeatCount/$maxRepeatedIdenticalCalls)',
        isError: true,
      );
      return _finalizeResponse(
        call,
        displayName: displayName,
        result: ToolResult.error(
          errorCode: 'LOOP_GUARD_ABORT',
          retryable: false,
          message:
              'Execution paused to prevent a repeated loop. Review executionState: do not recreate items that already succeeded; summarize completed items and ask the user how to handle any remaining ones.',
          data: {'executionState': _buildExecutionState()},
        ),
        recordAction: true,
      );
    }

    // 8. Deterministic Confirmation Gate for mutating / external actions.
    if (needsConfirmation) {
      final confId = 'conf_${++_confirmationSeq}';
      final preview = tool.buildConfirmationPreview(validated.args!);
      _pendingConfirmations[confId] = _PendingConfirmation(
        confirmationId: confId,
        actionCallId: call.id,
        signature: signature,
        tool: tool,
        validatedArgs: validated.args!,
        preview: preview,
      );
      _addAction(
        AgentActionRecord(
          callId: call.id,
          toolName: call.name,
          displayName: preview.title,
          status: AgentActionStatus.awaitingConfirmation,
          summary: preview.subtitle,
          confirmationId: confId,
          isReadOnly: false,
          timestamp: _clock(),
        ),
      );

      final wire = <String, dynamic>{
        'id': call.id,
        'name': call.name,
        'response': <String, dynamic>{
          'ok': false,
          'status': 'AWAITING_CONFIRMATION',
          'confirmationId': confId,
          'action': preview.title,
          'summary': preview.summary,
          'executionState': _buildExecutionState(),
          'instruction':
              'Ask the user naturally in your persona voice to confirm these exact details before calling $confirmToolName. For multiple staged items, ask once and call $confirmToolName with confirmAll=true once approved. Do not read confirmationIds aloud.',
        },
      };
      _cacheResponse(call.id, wire);
      return wire;
    }

    // 9. Execute read-only (or unconfirmed-exempt) tool directly with bounded retry.
    final isReadOnly = tool.safetyTier == ToolSafetyTier.readOnly;
    final token = CancellationToken();
    _inFlight[call.id] = _InFlightEntry(token, isReadOnly: isReadOnly);
    _addAction(
      AgentActionRecord(
        callId: call.id,
        toolName: call.name,
        displayName: displayName,
        status: AgentActionStatus.running,
        summary: 'Checking $displayName…',
        isReadOnly: isReadOnly,
        timestamp: _clock(),
      ),
    );
    _emitThinkingState();

    try {
      final result = await _runToolWithBoundedRetry(
        tool: tool,
        callId: call.id,
        validatedArgs: validated.args!,
        stepNumber: _turnSteps,
        token: token,
      );

      if (result == null || token.isCancelled || _disposed) {
        return null;
      }

      return _finalizeResponse(
        call,
        displayName: displayName,
        result: result,
        recordAction: true,
        existingAction: true,
      );
    } finally {
      _inFlight.remove(call.id);
      _emitThinkingState();
    }
  }

  Future<Map<String, dynamic>?> _handleConfirmMetaTool(LiveToolCall call) async {
    final targets = _selectPendingTargets(
      call.args,
      allFlagKey: 'confirmAll',
    );

    if (targets.matched.isEmpty) {
      final hasPending = _pendingConfirmations.isNotEmpty;
      final wire = <String, dynamic>{
        'id': call.id,
        'name': call.name,
        'response': ToolResult.error(
          errorCode: 'CONFIRMATION_NOT_FOUND',
          message: hasPending
              ? 'No matching confirmationId was found. There are still ${_pendingConfirmations.length} pending action(s); pass confirmAll=true or valid confirmationIds from executionState.'
              : 'There is no pending action matching that confirmation. It may have already been confirmed or cancelled.',
          data: {'executionState': _buildExecutionState()},
        ).toResponsePayload(),
      };
      _cacheResponse(call.id, wire);
      return wire;
    }

    // Single-target fast path preserves the direct ToolResult payload + executionState.
    if (!targets.isBatch && targets.matched.length == 1 && targets.notFoundIds.isEmpty) {
      final pending = targets.matched.single;
      final result = await _executeConfirmedPending(pending);
      if (_disposed || result == null) return null;

      final payload = <String, dynamic>{
        ...result.toResponsePayload(),
        'confirmationId': pending.confirmationId,
        'executionState': _buildExecutionState(),
      };
      final wire = <String, dynamic>{
        'id': call.id,
        'name': call.name,
        'response': payload,
      };
      _cacheResponse(call.id, wire);
      return wire;
    }

    // Batch confirmation path: execute all matched pending actions reliably and
    // return a full per-item ledger so the model knows every succeeded & failed item.
    final itemResults = <Map<String, dynamic>>[];
    var succeededCount = 0;
    var failedCount = 0;

    for (final pending in targets.matched) {
      if (_disposed) return null;
      final res = await _executeConfirmedPending(pending);
      if (_disposed) return null;
      if (res == null) continue;

      if (res.ok) {
        succeededCount++;
      } else {
        failedCount++;
      }
      itemResults.add({
        'confirmationId': pending.confirmationId,
        'tool': pending.tool.name,
        'title': pending.preview.title,
        'ok': res.ok,
        if (res.userMessage != null) 'message': res.userMessage,
        if (res.errorCode != null) 'errorCode': res.errorCode,
        if (!res.ok) 'retryable': res.retryable,
        if (res.requiredActionType != null)
          'requiredAction': res.requiredActionType,
      });
    }

    final allOk = failedCount == 0 && targets.notFoundIds.isEmpty;
    final summaryMsg = allOk
        ? 'Completed all $succeededCount confirmed action(s).'
        : 'Completed $succeededCount action(s); $failedCount failed'
            '${targets.notFoundIds.isNotEmpty ? '; ${targets.notFoundIds.length} unknown confirmationId(s)' : ''}. '
            'Do not recreate succeeded items; only address the failed items.';

    final wire = <String, dynamic>{
      'id': call.id,
      'name': call.name,
      'response': <String, dynamic>{
        'ok': allOk,
        'batch': true,
        'confirmedCount': targets.matched.length,
        'succeededCount': succeededCount,
        'failedCount': failedCount,
        if (targets.notFoundIds.isNotEmpty)
          'notFoundConfirmationIds': targets.notFoundIds,
        'message': summaryMsg,
        'results': itemResults,
        'executionState': _buildExecutionState(),
      },
    };
    _cacheResponse(call.id, wire);
    return wire;
  }

  Map<String, dynamic> _handleCancelMetaTool(LiveToolCall call) {
    final targets = _selectPendingTargets(
      call.args,
      allFlagKey: 'cancelAll',
    );

    if (targets.matched.isEmpty) {
      final wire = <String, dynamic>{
        'id': call.id,
        'name': call.name,
        'response': ToolResult.error(
          errorCode: 'CONFIRMATION_NOT_FOUND',
          message: 'No matching pending action was found to cancel.',
          data: {'executionState': _buildExecutionState()},
        ).toResponsePayload(),
      };
      _cacheResponse(call.id, wire);
      return wire;
    }

    final cancelledIds = <String>[];
    final cancelledTitles = <String>[];
    for (final pending in targets.matched) {
      _updateAction(
        pending.actionCallId,
        status: AgentActionStatus.cancelled,
        summary: 'Cancelled · ${pending.preview.title}',
        clearConfirmationId: true,
      );
      cancelledIds.add(pending.confirmationId);
      cancelledTitles.add(pending.preview.title);
    }

    final wire = <String, dynamic>{
      'id': call.id,
      'name': call.name,
      'response': ToolResult.success(
        data: {
          'cancelled': true,
          'cancelledCount': cancelledIds.length,
          if (cancelledIds.length == 1) 'confirmationId': cancelledIds.single,
          'confirmationIds': cancelledIds,
          'executionState': _buildExecutionState(),
        },
        userMessage: cancelledTitles.length == 1
            ? 'Cancelled ${cancelledTitles.single}.'
            : 'Cancelled ${cancelledTitles.length} pending actions.',
      ).toResponsePayload(),
    };
    _cacheResponse(call.id, wire);
    return wire;
  }

  ({
    List<_PendingConfirmation> matched,
    List<String> notFoundIds,
    bool isBatch,
  }) _selectPendingTargets(
    Map<String, dynamic> args, {
    required String allFlagKey,
  }) {
    final allFlag = args[allFlagKey] == true;
    final rawIds = args['confirmationIds'];
    final singleId = (args['confirmationId'] as String?)?.trim() ?? '';

    if (allFlag) {
      final all = _pendingConfirmations.values.toList(growable: false);
      _pendingConfirmations.clear();
      return (matched: all, notFoundIds: const [], isBatch: true);
    }

    if (rawIds is List && rawIds.isNotEmpty) {
      final matched = <_PendingConfirmation>[];
      final notFound = <String>[];
      for (final raw in rawIds) {
        final id = raw.toString().trim();
        if (id.isEmpty) continue;
        final item = _pendingConfirmations.remove(id);
        if (item != null) {
          matched.add(item);
        } else {
          notFound.add(id);
        }
      }
      return (matched: matched, notFoundIds: notFound, isBatch: true);
    }

    if (singleId.isNotEmpty) {
      final exact = _pendingConfirmations.remove(singleId);
      if (exact != null) {
        return (matched: [exact], notFoundIds: const [], isBatch: false);
      }
      // If the model slightly misremembered the ID and only one confirmation is
      // pending, gracefully resolve that sole pending action.
      if (_pendingConfirmations.length == 1) {
        final soleKey = _pendingConfirmations.keys.first;
        final sole = _pendingConfirmations.remove(soleKey)!;
        return (matched: [sole], notFoundIds: const [], isBatch: false);
      }
      return (matched: const [], notFoundIds: [singleId], isBatch: false);
    }

    // No explicit arguments provided: resolve if exactly one pending action exists.
    if (_pendingConfirmations.length == 1) {
      final soleKey = _pendingConfirmations.keys.first;
      final sole = _pendingConfirmations.remove(soleKey)!;
      return (matched: [sole], notFoundIds: const [], isBatch: false);
    }

    return (matched: const [], notFoundIds: const [], isBatch: false);
  }

  _PendingConfirmation? _findPendingBySignature(String signature) {
    for (final item in _pendingConfirmations.values) {
      if (item.signature == signature) return item;
    }
    return null;
  }

  Future<ToolResult?> _executeConfirmedPending(
    _PendingConfirmation pending,
  ) async {
    final token = CancellationToken();
    _inFlight[pending.actionCallId] = _InFlightEntry(token, isReadOnly: false);
    _updateAction(
      pending.actionCallId,
      status: AgentActionStatus.running,
      summary: 'Running ${pending.tool.displayName}…',
      clearConfirmationId: true,
    );
    _emitThinkingState();

    try {
      final result = await _runToolWithBoundedRetry(
        tool: pending.tool,
        callId: pending.actionCallId,
        validatedArgs: pending.validatedArgs,
        stepNumber: _turnSteps,
        token: token,
      );

      if (result == null || token.isCancelled || _disposed) return null;

      final status = result.ok
          ? AgentActionStatus.succeeded
          : (result.requiredActionType != null
              ? AgentActionStatus.permissionRequired
              : AgentActionStatus.failed);
      final summary = result.uiCardSubtitle ??
          result.uiCardTitle ??
          result.userMessage ??
          (result.ok
              ? '${pending.tool.displayName} complete'
              : '${pending.tool.displayName} failed');

      _recordLedgerOutcome(
        toolName: pending.tool.name,
        summary: summary,
        result: result,
      );

      _updateAction(
        pending.actionCallId,
        status: status,
        summary: summary,
        errorCode: result.errorCode,
        requiredActionType: result.requiredActionType,
        requiredActionLabel: result.requiredActionLabel,
        clearConfirmationId: true,
      );
      return result;
    } finally {
      _inFlight.remove(pending.actionCallId);
      _emitThinkingState();
    }
  }

  /// Executes [tool] with per-tool timeout and up to [maxAutoRetries] automatic
  /// retries for transient retryable failures (`TIMEOUT`, `SEARCH_UNAVAILABLE`).
  Future<ToolResult?> _runToolWithBoundedRetry({
    required AgentTool tool,
    required String callId,
    required Map<String, dynamic> validatedArgs,
    required int stepNumber,
    required CancellationToken token,
  }) async {
    var attempt = 0;
    while (true) {
      if (token.isCancelled || _disposed) return null;

      ToolResult result;
      try {
        final ctx = AgentContext(
          now: _clock,
          cancellationToken: token,
          permissionCoordinator: permissionCoordinator,
          conversationId: conversationId,
          personaId: personaId,
        );
        result = await tool
            .execute(
              ToolInvocation(
                callId: callId,
                toolName: tool.name,
                args: validatedArgs,
                stepNumber: stepNumber,
              ),
              ctx,
            )
            .timeout(tool.timeout);
      } on TimeoutException {
        if (token.isCancelled || _disposed) return null;
        result = ToolResult.error(
          errorCode: 'TIMEOUT',
          retryable: true,
          message: '${tool.displayName} timed out. You can ask to try again.',
        );
      } catch (e) {
        if (token.isCancelled || _disposed) return null;
        AppLogger.log(
          'AgentOrchestrator',
          'Unhandled tool failure in ${tool.name}: $e',
          isError: true,
        );
        result = ToolResult.error(
          errorCode: 'EXECUTION_ERROR',
          message: '${tool.displayName} encountered an unexpected error: $e',
        );
      }

      if (token.isCancelled || _disposed) return null;

      final shouldRetry = !result.ok &&
          result.retryable &&
          attempt < maxAutoRetries &&
          _autoRetryErrorCodes.contains(result.errorCode);

      if (!shouldRetry) {
        return result;
      }

      attempt++;
      AppLogger.log(
        'AgentOrchestrator',
        'Transient error (${result.errorCode}) in ${tool.name}; auto-retrying (attempt $attempt/$maxAutoRetries)…',
      );
      if (retryBackoff > Duration.zero) {
        await Future<void>.delayed(retryBackoff);
      }
    }
  }

  Map<String, dynamic> _finalizeResponse(
    LiveToolCall call, {
    required String displayName,
    required ToolResult result,
    required bool recordAction,
    bool existingAction = false,
  }) {
    final summary = result.uiCardSubtitle ??
        result.uiCardTitle ??
        result.userMessage ??
        (result.ok ? '$displayName complete' : '$displayName failed');

    if (recordAction) {
      _recordLedgerOutcome(
        toolName: call.name,
        summary: summary,
        result: result,
      );
    }

    final payload = <String, dynamic>{
      ...result.toResponsePayload(),
      if (!result.ok && !result.data.containsKey('executionState'))
        'executionState': _buildExecutionState(),
    };
    final wire = <String, dynamic>{
      'id': call.id,
      'name': call.name,
      'response': payload,
    };
    _cacheResponse(call.id, wire);

    if (recordAction) {
      final status = result.ok
          ? AgentActionStatus.succeeded
          : (result.requiredActionType != null
              ? AgentActionStatus.permissionRequired
              : AgentActionStatus.failed);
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

  void _recordLedgerOutcome({
    required String toolName,
    required String summary,
    required ToolResult result,
  }) {
    if (result.ok) {
      _turnCompleted.add({'tool': toolName, 'summary': summary});
      if (_turnCompleted.length > 50) {
        _turnCompleted.removeAt(0);
      }
    } else {
      _turnFailed.add({
        'tool': toolName,
        'summary': summary,
        if (result.errorCode != null) 'errorCode': result.errorCode,
        'retryable': result.retryable,
      });
      if (_turnFailed.length > 25) {
        _turnFailed.removeAt(0);
      }
    }
  }

  Map<String, dynamic> _buildExecutionState() {
    return <String, dynamic>{
      'completedInTurnCount': _turnCompleted.length,
      'failedInTurnCount': _turnFailed.length,
      'pendingConfirmationCount': _pendingConfirmations.length,
      if (_pendingConfirmations.isNotEmpty)
        'pendingConfirmations': [
          for (final p in _pendingConfirmations.values)
            {
              'confirmationId': p.confirmationId,
              'tool': p.tool.name,
              'summary': p.preview.summary,
            },
        ],
      if (_turnFailed.isNotEmpty)
        'failedItems': _turnFailed.take(10).toList(growable: false),
    };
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
    bool clearConfirmationId = false,
  }) {
    final index = _actions.indexWhere((a) => a.callId == callId);
    if (index == -1) return;
    _actions[index] = _actions[index].copyWith(
      status: status,
      summary: summary,
      errorCode: errorCode,
      requiredActionType: requiredActionType,
      requiredActionLabel: requiredActionLabel,
      clearConfirmationId: clearConfirmationId,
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
    _pendingConfirmations.clear();
    cancelAllInFlight();
    _actionsController.close();
    _thinkingController.close();
  }
}
