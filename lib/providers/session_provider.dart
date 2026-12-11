import 'dart:async';
import 'dart:collection';
import 'dart:io' show Platform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../agent/agent_providers.dart';
import '../agent/core/agent_tool.dart';
import '../agent/app_knowledge_catalog.dart';
import '../agent/core/agent_orchestrator.dart';
import '../router.dart';
import '../data/conversation_repository.dart';
import '../data/database.dart';
import '../models/persona.dart';
import '../models/session_state.dart';
import '../models/voice_profile.dart';
import 'history_provider.dart';
import 'settings_provider.dart';
import 'voice_provider.dart';
import '../services/app_logger.dart';
import '../services/assistant_service.dart';
import '../services/audio_service.dart';
import '../services/gemini_live_service.dart';
import '../services/persona_builder.dart';
import '../services/voice_preview_service.dart';

final sessionProvider = NotifierProvider<SessionNotifier, SessionState>(() {
  return SessionNotifier();
});

final geminiLiveSocketConnectorProvider = Provider(
  (ref) => GeminiLiveService.openSocket,
);

final assistantStatusReaderProvider = Provider<Future<AssistantStatus> Function()>(
  (ref) => AssistantService.getStatus,
);

final assistantForegroundStarterProvider =
    Provider<
      Future<bool> Function({
        required String invocationId,
        required String personaName,
        required String voiceName,
        required bool muted,
      })
    >(
      (ref) => ({
        required invocationId,
        required personaName,
        required voiceName,
        required muted,
      }) => AssistantService.startForegroundService(
        invocationId: invocationId,
        personaName: personaName,
        voiceName: voiceName,
        muted: muted,
      ),
    );

final assistantForegroundStopperProvider = Provider<Future<void> Function()>(
  (ref) => AssistantService.stopForegroundService,
);

class MissingConversationPersona implements Exception {
  const MissingConversationPersona(this.personaName);
  final String personaName;
}

class ConversationUnavailable implements Exception {
  const ConversationUnavailable();
}

class SessionNotifier extends Notifier<SessionState> {
  late final AudioService _audio;
  GeminiLiveService? _gemini;
  AgentOrchestrator? _orchestrator;
  bool _serverThinking = false;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  static const int _maxStartupAudioFrames = 75; // ~3.0s at 40 ms/frame
  final Queue<Uint8List> _pendingStartupAudio = Queue<Uint8List>();
  bool _pendingStartupAudioEnd = false;
  bool _userSpokeDuringStartup = false;
  final List<String> _pendingTexts = [];
  bool _startingCall = false;
  bool _endingCall = false;
  bool _pendingGracefulEnd = false;
  bool _pendingGracefulExit = false;
  bool _pendingGracefulEndTurnDone = false;
  bool _modelSpokeInCurrentTurn = false;
  bool _suppressDuplicateGoodbye = false;
  Timer? _gracefulEndTimer;
  VeloraScreenSpec? _pendingNavigationSpec;
  bool _pendingNavigationTurnDone = false;
  Timer? _pendingNavigationTimer;
  bool _openingConversation = false;
  bool _newTurnPending = true;
  final Map<String, int> _actionTurnIndex = <String, int>{};
  String? _greetingPrompt;
  String? _lastSyncedRuntimeSignature;

  // ---- Digital assistant coordination ---------------------------------------
  Future<void> _assistantOpQueue = Future<void>.value();
  String? _latestInvocationId;
  String? _activeAssistantInvocationId;
  bool _isAssistantOriginated = false;
  Future<bool>? _foregroundStart;
  String? _assistantActionLabel;
  String? _assistantActionType;
  DateTime _lastNativeAudioSync = DateTime.fromMillisecondsSinceEpoch(0);
  final Set<String> _seenInvocationIds = <String>{};

  // ---- Conversation history -------------------------------------------------
  // Writes are chained through [_historyQueue] so that a turn's row is always
  // inserted before the incremental transcript fragments that follow it are
  // applied to that row.
  Future<void> _historyQueue = Future<void>.value();
  Future<void> _historyStart = Future<void>.value();
  int? _conversationId;
  final Map<int, Future<int?>> _turnMessageIds = <int, Future<int?>>{};
  int _nextSequence = 0;
  Persona? _callPersona;
  VoiceProfile? _callVoice;
  String _callLanguage = 'English (US)';
  DateTime? _callStartedAt;
  DateTime? _chatStartedAt;
  ConversationRepository? _callRepo;

  @override
  SessionState build() {
    _audio = ref.read(audioServiceProvider);
    _audio.isPlaying.addListener(_onPlayingChanged);
    _audio.audioLevel.addListener(_onAudioLevelChanged);
    final endCallDispatcher = ref.read(endCallDispatcherProvider);
    final appExitDispatcher = ref.read(appExitDispatcherProvider);
    final appNavigationDispatcher = ref.read(appNavigationDispatcherProvider);
    endCallDispatcher.attach(_requestGracefulEndCall);
    appExitDispatcher.attach(_requestGracefulExitApp);
    appNavigationDispatcher.attach(_handleAppNavigation);
    ref.listen(settingsProvider, (_, _) {
      _syncLiveRuntimeStateIfActive();
    });
    ref.listen(toolPermissionStatusProvider, (_, _) {
      _syncLiveRuntimeStateIfActive();
    });
    ref.onDispose(() {
      endCallDispatcher.attach(null);
      appExitDispatcher.attach(null);
      appNavigationDispatcher.attach(null);
      _gracefulEndTimer?.cancel();
      _pendingNavigationTimer?.cancel();
      _cleanup();
    });
    return const SessionState();
  }

  Future<bool> _handleAppNavigation(VeloraScreenSpec spec) async {
    if (!ref.mounted || _endingCall) return false;
    // Queue navigation so Velora finishes speaking her confirmation response
    // before the screen transitions.
    _pendingNavigationSpec = spec;
    _pendingNavigationTurnDone = false;
    _pendingNavigationTimer?.cancel();
    AppLogger.log(
      'Session',
      'Queued post-speech navigation to ${spec.key} (${spec.route}).',
    );
    // Safety ceiling: guarantee navigation fires even if no spoken turn arrives.
    _pendingNavigationTimer = Timer(const Duration(milliseconds: 5500), () {
      _flushPendingNavigation();
    });
    return true;
  }

  void _schedulePendingNavigation(Duration delay) {
    if (_pendingNavigationSpec == null || _endingCall) return;
    _pendingNavigationTimer?.cancel();
    _pendingNavigationTimer = Timer(delay, _flushPendingNavigation);
  }

  void _cancelPendingNavigation({String? reason}) {
    if (_pendingNavigationSpec != null && reason != null) {
      AppLogger.log(
        'Session',
        'Cancelled pending navigation to ${_pendingNavigationSpec!.key} ($reason).',
      );
    }
    _pendingNavigationSpec = null;
    _pendingNavigationTurnDone = false;
    _pendingNavigationTimer?.cancel();
    _pendingNavigationTimer = null;
  }

  void _flushPendingNavigation() {
    final spec = _pendingNavigationSpec;
    if (spec == null || !ref.mounted || _endingCall) {
      _cancelPendingNavigation();
      return;
    }
    _pendingNavigationSpec = null;
    _pendingNavigationTurnDone = false;
    _pendingNavigationTimer?.cancel();
    _pendingNavigationTimer = null;
    unawaited(_executeAppNavigation(spec));
  }

  Future<void> _executeAppNavigation(VeloraScreenSpec spec) async {
    if (!ref.mounted || _endingCall) return;
    try {
      AppLogger.log(
        'Session',
        'Opening Velora screen after speech completion: ${spec.key} (${spec.route})',
      );
      if (_isAssistantOriginated && AssistantService.isAndroid) {
        final opened = await AssistantService.openMainApp(spec.route);
        if (opened) return;
      }
      final router = ref.read(goRouterProvider);
      final currentPath = router.routerDelegate.currentConfiguration.uri.path;
      if (currentPath == spec.route) return;
      if (spec.route == '/home') {
        router.go('/home');
      } else {
        unawaited(router.push(spec.route));
      }
    } catch (e) {
      AppLogger.log(
        'Session',
        'Navigation to ${spec.route} failed: $e',
        isError: true,
      );
    }
  }

  void _syncLiveRuntimeStateIfActive() {
    if (!ref.mounted || _endingCall || !state.isSessionActive) return;
    final gemini = _gemini;
    if (gemini == null || !gemini.isSetupComplete) return;

    final agentEnabled = ref.read(agentToolsEnabledProvider);
    final disabledToolIds = ref.read(disabledToolIdsProvider);
    final registry = ref.read(toolRegistryProvider);
    final activeUserTools = registry.userConfigurableTools
        .where((t) => agentEnabled && t.isSupported && !disabledToolIds.contains(t.name))
        .map((t) => t.name)
        .toList(growable: false);
    final disabledUserTools = registry.userConfigurableTools
        .where((t) => !agentEnabled || !t.isSupported || disabledToolIds.contains(t.name))
        .map((t) => t.name)
        .toList(growable: false);
    final perm = ref.read(toolPermissionStatusProvider).asData?.value;
    final allowInterrupt = state.allowInterrupt;

    final confirmOverrides = ref.read(toolConfirmationOverridesProvider);
    final activeAutoTools = registry.userConfigurableTools
        .where((t) => agentEnabled && t.isSupported && !disabledToolIds.contains(t.name))
        .where((t) => t.safetyTier == ToolSafetyTier.readOnly || !(confirmOverrides[t.name] ?? t.requiresConfirmation))
        .map((t) => t.name)
        .toList(growable: false);
    final activeConfirmTools = registry.userConfigurableTools
        .where((t) => agentEnabled && t.isSupported && !disabledToolIds.contains(t.name))
        .where((t) => t.safetyTier != ToolSafetyTier.readOnly && (confirmOverrides[t.name] ?? t.requiresConfirmation))
        .map((t) => t.name)
        .toList(growable: false);

    final signature = [
      'master=$agentEnabled',
      'active=${activeUserTools.join(",")}',
      'disabled=${disabledUserTools.join(",")}',
      'auto=${activeAutoTools.join(",")}',
      'confirm=${activeConfirmTools.join(",")}',
      'interrupt=$allowInterrupt',
      if (perm != null && perm.supported)
        'notif=${perm.notificationsGranted},exact=${perm.exactAlarmsGranted}',
    ].join('|');

    if (signature == _lastSyncedRuntimeSignature) return;
    _lastSyncedRuntimeSignature = signature;

    final note = StringBuffer('[Velora live state update: ');
    note.write('Agent Tools master switch is now ${agentEnabled ? "ON" : "OFF"}. ');
    if (agentEnabled) {
      note.write('Enabled tools: ${activeUserTools.isEmpty ? "none" : activeUserTools.join(", ")}. ');
      if (activeAutoTools.isNotEmpty) {
        note.write('Auto-run tools: ${activeAutoTools.join(", ")}. ');
      }
      if (activeConfirmTools.isNotEmpty) {
        note.write('Confirmation-gated tools: ${activeConfirmTools.join(", ")}. ');
      }
    }
    if (disabledUserTools.isNotEmpty) {
      note.write('Disabled tools: ${disabledUserTools.join(", ")}. ');
    }
    if (perm != null && perm.supported) {
      note.write(
        'Permissions: Notifications=${perm.notificationsGranted ? "GRANTED" : "MISSING"}, '
        'ExactAlarms=${perm.exactAlarmsGranted ? "GRANTED" : "MISSING"}. ',
      );
    }
    note.write('navigate_to_app_screen remains available to guide the user.]');

    gemini.sendClientContextNote(note.toString(), requestReply: false);
  }

  void _onAudioLevelChanged() {
    if (_activeAssistantInvocationId == null || !state.isSessionActive) return;
    final now = DateTime.now();
    if (now.difference(_lastNativeAudioSync).inMilliseconds < 80) return;
    _lastNativeAudioSync = now;
    _pushNativeAssistantState();
  }

  void _onPlayingChanged() {
    final playing = _audio.isPlaying.value;
    state = state.copyWith(
      isPlaying: playing,
      audioBytesSent: _gemini?.audioBytesSent ?? 0,
      audioBytesReceived: _gemini?.audioBytesReceived ?? 0,
    );
    _pushNativeAssistantState();
    if (!playing &&
        _pendingNavigationSpec != null &&
        _pendingNavigationTurnDone &&
        !_endingCall) {
      _schedulePendingNavigation(const Duration(milliseconds: 160));
    }
    if (!playing &&
        _pendingGracefulEnd &&
        _pendingGracefulEndTurnDone &&
        !_endingCall) {
      _scheduleGracefulDisconnectAfterAudio(const Duration(milliseconds: 220));
    }
  }

  void _pushNativeAssistantState() {
    if (!ref.mounted) return;
    final id = _activeAssistantInvocationId;
    if (!_isAssistantOriginated && id == null) return;
    final personaName =
        _callPersona?.name ?? ref.read(selectedPersonaProvider).name;
    final voiceName = _callVoice?.name ?? ref.read(selectedVoiceProvider).name;
    final recentActions = state.agentActions;
    final visibleActions = <AgentActionRecord>[
      for (final a in recentActions)
        if (a.status == AgentActionStatus.awaitingConfirmation ||
            a.status == AgentActionStatus.running)
          a,
    ];
    for (var i = recentActions.length - 1;
        i >= 0 && visibleActions.length < 4;
        i--) {
      final candidate = recentActions[i];
      if (!visibleActions.any((e) => e.callId == candidate.callId)) {
        visibleActions.add(candidate);
      }
    }
    final toolActionMaps = visibleActions
        .map(
          (a) => <String, dynamic>{
            'callId': a.callId,
            'toolName': a.toolName,
            'displayName': a.displayName,
            'status': a.status.name,
            'summary': a.summary,
            'confirmationId': a.confirmationId,
            'requiredActionType': a.requiredActionType,
            'requiredActionLabel': a.requiredActionLabel,
          },
        )
        .toList(growable: false);

    unawaited(
      AssistantService.updateSessionState(
        invocationId: id,
        active: state.isSessionActive,
        callState: state.callState.name,
        muted: state.muted,
        isPlaying: state.isPlaying,
        audioLevel: _audio.audioLevel.value,
        personaName: personaName,
        voiceName: voiceName,
        userCaption: state.userCaption,
        modelCaption: state.modelCaption,
        error: state.error,
        actionLabel: _assistantActionLabel,
        actionType: _assistantActionType,
        toolActions: toolActionMaps,
      ),
    );
  }

  void _wireGemini(GeminiLiveService gemini) {
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    _subscriptions.clear();

    _subscriptions.add(
      gemini.stateStream.listen((callState) {
        if (_endingCall) return;
        final isReconnecting = callState == LiveCallState.connecting;
        state = state.copyWith(
          callState: callState,
          error: isReconnecting ? null : gemini.lastError,
          clearError: isReconnecting || gemini.lastError == null,
          audioBytesSent: gemini.audioBytesSent,
          audioBytesReceived: gemini.audioBytesReceived,
        );
        if (callState == LiveCallState.error ||
            callState == LiveCallState.disconnected) {
          unawaited(endCall(preserveError: true));
          return;
        }
        _pushNativeAssistantState();
      }),
    );

    _subscriptions.add(
      gemini.audioOutput.listen((chunk) {
        if (_suppressDuplicateGoodbye) return;
        _modelSpokeInCurrentTurn = true;
        _audio.playPcmChunk(chunk);
      }),
    );

    _subscriptions.add(
      gemini.onSetupComplete.listen((_) {
        _flushPendingStartupAudio(gemini);
        _flushPendingTexts();
        _orchestrator?.flushPendingResponses();
      }),
    );

    _subscriptions.add(
      gemini.onInterrupted.listen((_) {
        unawaited(_audio.clearBuffer());
        _orchestrator?.cancelAllInFlight(readOnlyOnly: true);
        _cancelPendingNavigation(reason: 'user interrupted');
        _serverThinking = false;
        _modelSpokeInCurrentTurn = false;
        _newTurnPending = true;
        unawaited(HapticFeedback.lightImpact());
        state = state.copyWith(
          isPlaying: false,
          isThinking: false,
          callState: LiveCallState.listening,
        );
        _pushNativeAssistantState();
      }),
    );

    _subscriptions.add(
      gemini.onTurnComplete.listen((_) {
        _newTurnPending = true;
        _serverThinking = false;
        _orchestrator?.resetTurnBudget();
        state = state.copyWith(
          isThinking: _orchestrator?.hasInFlightTools ?? false,
        );
        if (_pendingNavigationSpec != null && !_endingCall) {
          _pendingNavigationTurnDone = true;
          if (!_audio.isPlaying.value) {
            _schedulePendingNavigation(const Duration(milliseconds: 180));
          } else {
            // Bounded fallback while local PCM audio finishes draining.
            _schedulePendingNavigation(const Duration(milliseconds: 2800));
          }
        }
        if (_pendingGracefulEnd && !_endingCall) {
          _pendingGracefulEndTurnDone = true;
          _suppressDuplicateGoodbye = true;
          if (!_audio.isPlaying.value) {
            _scheduleGracefulDisconnectAfterAudio(
              const Duration(milliseconds: 220),
            );
          } else {
            _scheduleGracefulDisconnectAfterAudio(
              const Duration(milliseconds: 2800),
            );
          }
        }
        _modelSpokeInCurrentTurn = false;
      }),
    );

    _subscriptions.add(
      gemini.toolCalls.listen((calls) {
        unawaited(_orchestrator?.handleToolCalls(calls));
      }),
    );

    _subscriptions.add(
      gemini.toolCallCancellations.listen((ids) {
        _orchestrator?.cancelCalls(ids);
      }),
    );

    _subscriptions.add(
      gemini.interactionStatusStream.listen((status) {
        _serverThinking = status == 'IN_PROGRESS';
        state = state.copyWith(
          isThinking: _serverThinking || (_orchestrator?.hasInFlightTools ?? false),
        );
      }),
    );

    if (_orchestrator != null) {
      final orch = _orchestrator!;
      _subscriptions.add(
        orch.actionsStream.listen((actions) {
          if (!ref.mounted) return;
          final latestPerm = actions
              .where((a) => a.status == AgentActionStatus.permissionRequired)
              .lastOrNull;
          if (latestPerm != null) {
            _assistantActionLabel = latestPerm.requiredActionLabel;
            _assistantActionType = latestPerm.requiredActionType;
          }
          final touchedIndices = <int>{};
          final updatedTranscripts = _mergeActionsIntoTranscripts(
            state.transcripts,
            actions,
            touchedIndices: touchedIndices,
          );
          for (final idx in touchedIndices) {
            if (idx >= 0 && idx < updatedTranscripts.length) {
              _persistTranscriptTurn(idx, updatedTranscripts[idx]);
            }
          }
          state = state.copyWith(
            agentActions: actions,
            transcripts: updatedTranscripts,
          );
          _pushNativeAssistantState();
        }),
      );
      _subscriptions.add(
        orch.thinkingStream.listen((toolsRunning) {
          if (!ref.mounted) return;
          state = state.copyWith(isThinking: _serverThinking || toolsRunning);
        }),
      );
    }

    _subscriptions.add(gemini.transcripts.listen(_onTranscript));
  }

  void _onTranscript(TranscriptEvent event) {
    if (event.isUser && event.text.trim() == _greetingPrompt) return;
    if (!event.isUser && _suppressDuplicateGoodbye) return;
    if (event.isUser) {
      _modelSpokeInCurrentTurn = false;
    } else {
      _modelSpokeInCurrentTurn = true;
    }

    // Clean any markdown formatting marks (*, _, `, #, ~) so text displays naturally
    String cleanChunk = event.text
        .replaceAll(RegExp(r'[\*\_`#~]'), '')
        .replaceAll(RegExp(r'\s+'), ' ');

    if (cleanChunk.trim().isEmpty) return;

    final speaker = event.isUser ? Speaker.user : Speaker.assistant;
    final newEntries = List<TranscriptEntry>.from(state.transcripts);

    if (newEntries.isNotEmpty &&
        newEntries.last.speaker == speaker &&
        !_newTurnPending) {
      // Append chunk to current speaker's active turn while preserving inline actions
      final turnIndex = newEntries.length - 1;
      final last = newEntries.removeLast();
      final mergedEntry = TranscriptEntry(
        speaker: speaker,
        text: last.text + cleanChunk,
        timestamp: last.timestamp,
        actions: last.actions,
      );
      newEntries.add(mergedEntry);
      _persistTranscriptTurn(turnIndex, mergedEntry);
    } else {
      // Start a fresh turn for this speaker
      final turnIndex = newEntries.length;
      final freshEntry = TranscriptEntry(
        speaker: speaker,
        text: cleanChunk,
        timestamp: DateTime.now(),
      );
      newEntries.add(freshEntry);
      _newTurnPending = false;
      _persistTranscriptTurn(turnIndex, freshEntry);
    }

    String user = state.userCaption;
    String model = state.modelCaption;
    if (event.isUser) {
      user = newEntries.last.text;
    } else {
      model = newEntries.last.text;
    }

    state = state.copyWith(
      userCaption: user,
      modelCaption: model,
      transcripts: newEntries,
    );
    _pushNativeAssistantState();
  }

  /// Embeds agent tool actions chronologically inside the exact assistant turn
  /// where they occurred instead of docking them above the microphone.
  List<TranscriptEntry> _mergeActionsIntoTranscripts(
    List<TranscriptEntry> current,
    List<AgentActionRecord> actions, {
    Set<int>? touchedIndices,
  }) {
    if (actions.isEmpty) return current;
    final updated = List<TranscriptEntry>.from(current);
    for (final action in actions) {
      var targetIdx = _actionTurnIndex[action.callId];
      if (targetIdx == null || targetIdx < 0 || targetIdx >= updated.length) {
        if (updated.isNotEmpty &&
            updated.last.speaker == Speaker.assistant &&
            !_newTurnPending) {
          targetIdx = updated.length - 1;
        } else {
          updated.add(
            TranscriptEntry(
              speaker: Speaker.assistant,
              text: '',
              timestamp: action.timestamp,
              actions: [action],
            ),
          );
          targetIdx = updated.length - 1;
          _newTurnPending = false;
        }
        _actionTurnIndex[action.callId] = targetIdx;
      }
      final entry = updated[targetIdx];
      final nextActions = List<AgentActionRecord>.from(entry.actions);
      final existingIdx = nextActions.indexWhere(
        (a) => a.callId == action.callId,
      );
      if (existingIdx >= 0) {
        nextActions[existingIdx] = action;
      } else {
        nextActions.add(action);
      }
      updated[targetIdx] = entry.copyWith(actions: nextActions);
      touchedIndices?.add(targetIdx);
    }
    return updated;
  }

  // ---- Conversation history persistence -------------------------------------

  void _beginCallRecording(
    VoiceProfile voice,
    Persona persona,
    String language,
    DateTime startedAt,
  ) {
    _chatStartedAt ??= startedAt;
    _callPersona ??= persona;
    _callVoice ??= voice;
    if (_conversationId == null) _callLanguage = language;
    _callStartedAt = startedAt;
    _callRepo = _resolveRepo();
  }

  /// History storage is best-effort: a database that cannot be opened (or a
  /// `ref` that is already disposed) must never break a live call.
  ConversationRepository? _resolveRepo() {
    final cached = _callRepo;
    if (cached != null) return cached;
    try {
      return _callRepo = ref.read(conversationRepositoryProvider);
    } catch (e) {
      AppLogger.log(
        'History',
        'Conversation history is unavailable: $e',
        isError: true,
      );
      return null;
    }
  }

  /// Serialises history writes so that a turn's row is always created before
  /// the transcript fragments that extend it are written.
  void _enqueueHistory(String label, Future<void> Function() task) {
    _historyQueue = _historyQueue.then((_) => task()).catchError((Object e) {
      AppLogger.log('History', '$label failed: $e', isError: true);
    });
  }

  /// Reuses the visible chat's row across calls. Wait for the previous call's
  /// writes before reopening it, so late finalization cannot close this call.
  Future<void> _startConversationRecord() async {
    await _historyQueue;
    final repo = _resolveRepo();
    if (repo == null) return;

    final conversationId = _conversationId;
    final persona = _callPersona ?? Persona.getById('companion');
    final voice = _callVoice ?? VoiceProfile.getById('ursa');

    try {
      if (conversationId != null &&
          await repo.resumeConversation(conversationId)) {
        return;
      }

      // A user may have deleted the saved entry while the chat stayed visible.
      // Recreate that visible chat before appending the next call's turns.
      _conversationId = await repo.startConversation(
        startedAt: _chatStartedAt ?? DateTime.now(),
        personaId: persona.id,
        personaName: persona.name,
        persona: persona,
        voiceId: voice.id,
        voiceName: voice.name,
        language: _callLanguage,
      );
      if (ref.mounted) {
        state = state.copyWith(conversationId: _conversationId);
      }
      _turnMessageIds.clear();
      _nextSequence = 0;
      for (var i = 0; i < state.transcripts.length; i++) {
        final entry = state.transcripts[i];
        final msgId = await repo.appendMessage(
          conversationId: _conversationId!,
          speaker: entry.speaker,
          content: entry.text,
          timestamp: entry.timestamp,
          sequence: _nextSequence++,
          actions: entry.actions,
        );
        _turnMessageIds[i] = Future<int?>.value(msgId);
      }
    } catch (e) {
      AppLogger.log(
        'History',
        'Could not start conversation record: $e',
        isError: true,
      );
      _conversationId = null;
    }
  }

  /// Persists or updates a specific transcript turn (both text and inline tool actions)
  /// so leaving and reopening a chat restores the exact tool-calling history.
  void _persistTranscriptTurn(int turnIndex, TranscriptEntry entry) {
    final conversationId = _conversationId;
    final repo = _resolveRepo();
    if (conversationId == null || repo == null) return;

    final existingFuture = _turnMessageIds[turnIndex];
    if (existingFuture == null) {
      final sequence = _nextSequence++;
      final inserted = Completer<int?>();
      _turnMessageIds[turnIndex] = inserted.future;
      final actionsSnapshot = List<AgentActionRecord>.unmodifiable(entry.actions);
      _enqueueHistory('record turn', () async {
        try {
          inserted.complete(
            await repo.appendMessage(
              conversationId: conversationId,
              speaker: entry.speaker,
              content: entry.text,
              timestamp: entry.timestamp,
              sequence: sequence,
              actions: actionsSnapshot,
            ),
          );
        } catch (_) {
          inserted.complete(null);
          rethrow;
        }
      });
    } else {
      final actionsSnapshot = List<AgentActionRecord>.unmodifiable(entry.actions);
      _enqueueHistory('update turn', () async {
        final messageId = await existingFuture;
        if (messageId == null) return;
        await repo.updateMessageContent(
          messageId: messageId,
          content: entry.text,
          actions: actionsSnapshot,
        );
      });
    }
  }

  /// Saves the end of a call while retaining the visible chat's identity.
  void _finalizeStoredConversation() {
    final conversationId = _conversationId;
    final startedAt = _callStartedAt;
    _callStartedAt = null;
    if (conversationId == null || startedAt == null) return;
    final endedAt = DateTime.now();

    final repo = _resolveRepo();
    if (repo == null) return;
    _enqueueHistory('finalize conversation', () async {
      if (await repo.countMessages(conversationId) == 0) {
        await repo.deleteConversation(conversationId);
        if (_conversationId == conversationId) {
          _conversationId = null;
          if (ref.mounted) state = state.copyWith(clearConversationId: true);
        }
        return;
      }
      await repo.finishConversation(
        conversationId: conversationId,
        endedAt: endedAt,
        callDuration: endedAt.difference(startedAt),
      );
      if (ref.mounted) {
        ref.invalidate(conversationCountProvider);
        ref.invalidate(conversationByIdProvider(conversationId));
        ref.invalidate(conversationMessagesProvider(conversationId));
      }
    });
  }

  /// Releases the visible chat so the next one gets its own saved identity.
  void _releaseStoredConversation() {
    _conversationId = null;
    _turnMessageIds.clear();
    _nextSequence = 0;
    _chatStartedAt = null;
    _callPersona = null;
    _callVoice = null;
    ref.read(settingsProvider.notifier).releaseConversationPersona();
  }

  Future<void> _stopAssistantForegroundIfNeeded() async {
    final foregroundStart = _foregroundStart;
    if (foregroundStart == null && _activeAssistantInvocationId == null) return;
    _pushNativeAssistantState();
    _isAssistantOriginated = false;
    _activeAssistantInvocationId = null;
    _foregroundStart = null;
    if (foregroundStart == null) return;
    try {
      await foregroundStart;
      await ref.read(assistantForegroundStopperProvider)();
    } catch (_) {}
  }

  Future<bool> _startForeground(
    String invocationId,
    Persona persona,
    VoiceProfile voice,
  ) {
    return _foregroundStart = ref.read(assistantForegroundStarterProvider)(
      invocationId: invocationId,
      personaName: persona.name,
      voiceName: voice.name,
      muted: _audio.isMuted,
    );
  }

  Future<void> startCall() async {
    if (_startingCall ||
        _endingCall ||
        _openingConversation ||
        state.isSessionActive) {
      return;
    }

    _isAssistantOriginated = false;
    _activeAssistantInvocationId = null;
    _assistantActionLabel = null;
    _assistantActionType = null;

    final apiKey = (ref.read(apiKeyProvider) ?? '').trim();
    if (apiKey.isEmpty) {
      state = state.copyWith(
        callState: LiveCallState.error,
        error: 'Add your Gemini API key in Settings to start a call.',
      );
      return;
    }

    final voice = ref.read(selectedVoiceProvider);
    final persona = ref.read(selectedPersonaProvider);
    final language = ref.read(languageProvider);

    await _connectAndStartListening(
      apiKey: apiKey,
      voice: voice,
      persona: persona,
      language: language,
      sendGreeting: false,
      headlessCheck: false,
    );
  }

  /// Opens an active call or starts listening with a fresh conversation.
  Future<void> startFreshAssistantChat(String invocationId) {
    if (_seenInvocationIds.contains(invocationId)) {
      return Future<void>.value();
    }
    _seenInvocationIds.add(invocationId);
    if (state.isSessionActive && _activeAssistantInvocationId != null) {
      return Future<void>.value();
    }
    _latestInvocationId = invocationId;

    return _enqueueAssistantOp(() async {
      if (_latestInvocationId != invocationId || !ref.mounted) return;

      await ref.read(settingsProvider.notifier).ready;
      if (_latestInvocationId != invocationId || !ref.mounted) return;

      if (state.isSessionActive) {
        _activeAssistantInvocationId ??= invocationId;
        _pushNativeAssistantState();
        return;
      }

      _pendingTexts.clear();
      _releaseStoredConversation();
      _isAssistantOriginated = true;
      _activeAssistantInvocationId = invocationId;
      _assistantActionLabel = null;
      _assistantActionType = null;
      state = SessionState(
        allowInterrupt: state.allowInterrupt,
        muted: _audio.isMuted,
      );
      _newTurnPending = true;
      await _historyQueue;
      if (_latestInvocationId != invocationId || !ref.mounted) return;

      final settings = ref.read(settingsProvider);
      final libraryPersona = Persona.findById(
        settings.selectedPersonaId,
        custom: settings.customPersonas,
      );
      final persona = libraryPersona ?? Persona.getById('companion');
      if (libraryPersona == null && settings.selectedPersonaId != 'companion') {
        await ref
            .read(settingsProvider.notifier)
            .updateSelectedPersonaId('companion');
      }
      final voice = VoiceProfile.getById(ref.read(selectedVoiceIdProvider));
      final language = ref.read(languageProvider);

      final apiKey = (ref.read(apiKeyProvider) ?? '').trim();
      if (apiKey.isEmpty) {
        _assistantActionLabel = 'Enter API key';
        _assistantActionType = 'apiKey';
        state = state.copyWith(
          callState: LiveCallState.error,
          error: 'Add your Gemini API key in Settings to use Velora Assistant.',
        );
        _pushNativeAssistantState();
        return;
      }

      final status = await ref.read(assistantStatusReaderProvider)();
      if (_latestInvocationId != invocationId || !ref.mounted) return;

      if (!status.microphoneGranted) {
        _assistantActionLabel = 'Allow microphone';
        _assistantActionType = 'micPermission';
        state = state.copyWith(
          callState: LiveCallState.error,
          error:
              'Allow microphone access in Digital assistant settings to start listening.',
        );
        _pushNativeAssistantState();
        return;
      }

      if (!status.notificationsEnabled) {
        _assistantActionLabel = 'Enable notifications';
        _assistantActionType = 'notifications';
        state = state.copyWith(
          callState: LiveCallState.error,
          error: 'Enable notifications so Velora can run in the background.',
        );
        _pushNativeAssistantState();
        return;
      }

      final fgsStarted = await _startForeground(invocationId, persona, voice);
      if (_latestInvocationId != invocationId || !ref.mounted) {
        await _stopAssistantForegroundIfNeeded();
        return;
      }
      if (!fgsStarted) {
        _assistantActionLabel = 'Open settings';
        _assistantActionType = 'assistantSettings';
        state = state.copyWith(
          callState: LiveCallState.error,
          error: 'Could not start background assistant service.',
        );
        await _stopAssistantForegroundIfNeeded();
        return;
      }

      await _connectAndStartListening(
        apiKey: apiKey,
        voice: voice,
        persona: persona,
        language: language,
        sendGreeting: false,
        headlessCheck: true,
        invocationId: invocationId,
      );
    });
  }

  Future<void> _enqueueAssistantOp(Future<void> Function() task) {
    final next = _assistantOpQueue.then((_) => task()).catchError((Object e) {
      AppLogger.log('Assistant', 'Assistant operation failed: $e', isError: true);
    });
    _assistantOpQueue = next;
    return next;
  }

  void toggleMuteFromAssistant(String? invocationId) {
    if (invocationId != null &&
        _activeAssistantInvocationId != null &&
        invocationId != _activeAssistantInvocationId) {
      return;
    }
    if (!state.isSessionActive) return;
    toggleMute();
  }

  Future<void> endAssistantSession(String? invocationId) {
    if (invocationId != null &&
        invocationId != (_activeAssistantInvocationId ?? _latestInvocationId)) {
      return Future<void>.value();
    }
    _latestInvocationId = null;
    return endCall();
  }

  Future<void> handleAssistantRoleChanged(bool isDefault) async {
    if (isDefault) return;
    if (_isAssistantOriginated && (state.isSessionActive || _startingCall)) {
      await endAssistantSession(_activeAssistantInvocationId);
    }
  }

  Future<void> _connectAndStartListening({
    required String apiKey,
    required VoiceProfile voice,
    required Persona persona,
    required String language,
    required bool sendGreeting,
    required bool headlessCheck,
    String? invocationId,
  }) async {
    final agentEnabled = ref.read(agentToolsEnabledProvider);
    final disabledToolIds = ref.read(disabledToolIdsProvider);
    final registry = ref.read(toolRegistryProvider);
    final declarations = registry.buildFunctionDeclarations(
      agentEnabled: agentEnabled,
      disabledToolIds: disabledToolIds,
    );

    final activeTools = registry.activeTools(
      agentEnabled: agentEnabled,
      disabledToolIds: disabledToolIds,
    );
    final activeNames = [for (final t in activeTools) t.name];
    final disabledNames = [
      for (final t in registry.userConfigurableTools)
        if (!activeNames.contains(t.name)) t.name,
    ];
    bool? notifGranted;
    bool? exactGranted;
    bool? clockAvail;
    bool? isDefaultAssistant;
    try {
      final permStatus = await ref
          .read(permissionCoordinatorProvider)
          .getStatus();
      if (permStatus.supported) {
        notifGranted = permStatus.notificationsGranted;
        exactGranted = permStatus.exactAlarmsGranted;
        clockAvail = permStatus.clockAppAvailable;
      }
    } catch (_) {}
    try {
      final assistantStatus = await ref.read(assistantStatusReaderProvider)();
      if (assistantStatus.supported) {
        isDefaultAssistant = assistantStatus.isDefaultAssistant;
      }
    } catch (_) {}

    final selectedModelForPrompt = ref.read(selectedModelProvider);
    final themeModeForPrompt = ref.read(themeModeProvider);
    final allowInterruptNow = state.allowInterrupt;

    _lastSyncedRuntimeSignature = [
      'master=$agentEnabled',
      'active=${registry.userConfigurableTools.where((t) => activeNames.contains(t.name)).map((t) => t.name).join(",")}',
      'disabled=${disabledNames.join(",")}',
      'interrupt=$allowInterruptNow',
      if (notifGranted != null && exactGranted != null)
        'notif=$notifGranted,exact=$exactGranted',
    ].join('|');

    final systemPrompt = PersonaBuilder.buildSystemInstruction(
      voice,
      persona,
      language,
      toolsEnabled: agentEnabled,
      runtimeContext: VeloraRuntimeContext(
        toolsEnabled: agentEnabled,
        agentMasterEnabled: agentEnabled,
        webSearchEnabled: agentEnabled && activeNames.contains('web_search'),
        enabledToolNames: activeNames,
        disabledToolNames: disabledNames,
        autoToolNames: registry.userConfigurableTools
            .where((t) => agentEnabled && t.isSupported && !disabledToolIds.contains(t.name))
            .where((t) => t.safetyTier == ToolSafetyTier.readOnly || !(ref.read(toolConfirmationOverridesProvider)[t.name] ?? t.requiresConfirmation))
            .map((t) => t.name)
            .toList(growable: false),
        confirmToolNames: registry.userConfigurableTools
            .where((t) => agentEnabled && t.isSupported && !disabledToolIds.contains(t.name))
            .where((t) => t.safetyTier != ToolSafetyTier.readOnly && (ref.read(toolConfirmationOverridesProvider)[t.name] ?? t.requiresConfirmation))
            .map((t) => t.name)
            .toList(growable: false),
        notificationsGranted: notifGranted,
        exactAlarmsGranted: exactGranted,
        clockAppAvailable: clockAvail,
        allowInterrupt: allowInterruptNow,
        isDefaultAssistant: isDefaultAssistant,
        activeModelName: selectedModelForPrompt.name,
        themeLabel: themeModeForPrompt.name,
        hasApiKey: apiKey.trim().isNotEmpty,
      ),
    );

    final startedAt = DateTime.now();
    _beginCallRecording(voice, persona, language, startedAt);
    _startingCall = true;
    state = state.copyWith(
      callState: LiveCallState.connecting,
      startedAt: _chatStartedAt,
      clearError: true,
      userCaption: '',
      modelCaption: '',
    );
    _newTurnPending = true;
    _greetingPrompt = null;
    _pushNativeAssistantState();

    try {
      await ref.read(voicePreviewServiceProvider).stop();
      if (!headlessCheck) {
        final status = await Permission.microphone.request();
        if (_endingCall || !state.isSessionActive) return;
        if (!status.isGranted) {
          state = state.copyWith(
            callState: LiveCallState.error,
            error: 'Microphone permission is required for voice calling.',
          );
          if (status.isPermanentlyDenied) await openAppSettings();
          return;
        }
        final assistantStatus = await ref.read(assistantStatusReaderProvider)();
        if (_endingCall || !state.isSessionActive) return;
        if (assistantStatus.supported ||
            (AssistantService.isAndroid && Platform.isAndroid)) {
          final notificationsEnabled =
              assistantStatus.notificationsEnabled ||
              await AssistantService.requestNotificationPermission();
          if (_endingCall || !state.isSessionActive) return;
          if (!notificationsEnabled) {
            state = state.copyWith(
              callState: LiveCallState.error,
              error:
                  'Enable Velora notifications in Android Settings to start a voice call.',
            );
            return;
          }
          final callId = _activeAssistantInvocationId ??=
              'call-${startedAt.microsecondsSinceEpoch}';
          _pushNativeAssistantState();
          final started = await _startForeground(callId, persona, voice);
          if (_endingCall || !state.isSessionActive) return;
          if (!started) {
            state = state.copyWith(
              callState: LiveCallState.error,
              error:
                  'Could not show the ongoing voice notification. Check Velora’s notification settings.',
            );
            return;
          }
        }
      }
      if (invocationId != null && _latestInvocationId != invocationId) return;

      await _audio.initAudio();
      if (_endingCall || !state.isSessionActive) return;
      if (invocationId != null && _latestInvocationId != invocationId) return;
      _audio.allowBargeIn = state.allowInterrupt;

      final selectedModel = ref.read(selectedModelProvider);
      final effectiveVoiceName =
          voice.requiresGemini4 && selectedModel.id != 'gemini-4-live'
          ? 'Puck'
          : voice.name;
      final gemini = GeminiLiveService(
        apiKey: apiKey,
        modelId: selectedModel.apiModelId,
        voiceName: effectiveVoiceName,
        systemPrompt: systemPrompt,
        functionDeclarations: declarations,
        conversationHistory: () => state.transcripts
            .where((entry) => entry.text.trim().isNotEmpty)
            .map(
              (entry) => TranscriptEvent(
                isUser: entry.speaker == Speaker.user,
                text: entry.text,
              ),
            ),
        connectSocket: ref.read(geminiLiveSocketConnectorProvider),
      );
      _orchestrator?.dispose();
      _orchestrator = AgentOrchestrator(
        registry: registry,
        permissionCoordinator: ref.read(permissionCoordinatorProvider),
        sendResponses: gemini.sendToolResponses,
        isToolAllowedNow: (toolName) => registry.isToolEnabled(
          toolName,
          agentEnabled: ref.read(agentToolsEnabledProvider),
          disabledToolIds: ref.read(disabledToolIdsProvider),
        ),
        shouldRequireConfirmation: (tool) {
          if (tool.safetyTier == ToolSafetyTier.readOnly) return false;
          final overrides = ref.read(toolConfirmationOverridesProvider);
          return overrides[tool.name] ?? tool.requiresConfirmation;
        },
        conversationId: _conversationId,
        personaId: persona.id,
      );
      _gemini?.dispose();
      _gemini = gemini;
      _pendingStartupAudio.clear();
      _pendingStartupAudioEnd = false;
      _userSpokeDuringStartup = false;
      _wireGemini(gemini);

      // Start microphone capture & conversation registration IN PARALLEL with
      // the WebSocket handshake so hardware AEC/AGC is already warm and any
      // words spoken right as Velora connects are buffered and flushed at 0 ms.
      _historyStart = _startConversationRecord();
      Future<void>? micStartFuture;
      if (_audio.isAudioSupported) {
        micStartFuture = _audio.startRecording(
          (Uint8List chunk) {
            if (_endingCall) return;
            if (gemini.isSetupComplete) {
              if (_pendingStartupAudio.isNotEmpty) {
                _flushPendingStartupAudio(gemini);
              }
              gemini.sendAudioChunk(chunk);
            } else {
              _userSpokeDuringStartup = true;
              _pendingStartupAudio.addLast(chunk);
              while (_pendingStartupAudio.length > _maxStartupAudioFrames) {
                _pendingStartupAudio.removeFirst();
              }
            }
          },
          onGateClosed: () {
            if (_endingCall) return;
            if (gemini.isSetupComplete) {
              _flushPendingStartupAudio(gemini);
              gemini.sendAudioStreamEnd();
            } else if (_pendingStartupAudio.isNotEmpty) {
              _pendingStartupAudioEnd = true;
            }
          },
          onBargeIn: () {
            if (_endingCall || !state.isSessionActive) return;
            AppLogger.log('Session', 'Instant local barge-in detected; halting playback.');
            _cancelPendingNavigation(reason: 'local barge-in');
            _serverThinking = false;
            state = state.copyWith(
              isPlaying: false,
              isThinking: false,
              callState: LiveCallState.listening,
            );
            _pushNativeAssistantState();
          },
        );
      } else {
        AppLogger.log(
          'UI',
          'Audio not supported on this platform. Use console for text.',
          isError: true,
        );
      }

      await gemini.connect();
      if (_endingCall) {
        await _audio.stopRecording();
        return;
      }
      if (invocationId != null && _latestInvocationId != invocationId) {
        await _audio.stopRecording();
        await gemini.disconnect();
        return;
      }
      if (!gemini.isSetupComplete &&
          gemini.currentState != LiveCallState.disconnected &&
          gemini.currentState != LiveCallState.error) {
        await gemini.stateStream.firstWhere(
          (phase) =>
              phase == LiveCallState.listening ||
              phase == LiveCallState.error ||
              phase == LiveCallState.disconnected,
        );
      }
      if (_endingCall || !gemini.isSetupComplete) {
        await _audio.stopRecording();
        return;
      }
      if (invocationId != null && _latestInvocationId != invocationId) {
        await _audio.stopRecording();
        await gemini.disconnect();
        return;
      }

      if (micStartFuture != null) {
        await micStartFuture;
        if (_endingCall || !state.isSessionActive) {
          await _audio.stopRecording();
          return;
        }
      }

      await _historyStart;
      if (_endingCall || !state.isSessionActive) {
        await _audio.stopRecording();
        _finalizeStoredConversation();
        return;
      }

      // Flush any startup speech captured during the handshake.
      _flushPendingStartupAudio(gemini);

      if (sendGreeting &&
          !_userSpokeDuringStartup &&
          _pendingStartupAudio.isEmpty &&
          state.transcripts.isEmpty &&
          _pendingTexts.isEmpty &&
          gemini.isSetupComplete) {
        final greetingPrompt =
            'Hello! Please introduce yourself warmly and briefly in 1 or 2 spoken sentences as ${persona.name}.';
        _greetingPrompt = greetingPrompt;
        gemini.sendText(greetingPrompt);
      }
    } catch (e) {
      if (_endingCall || state.callState == LiveCallState.disconnected) return;
      AppLogger.log('UI', 'Could not start the call: $e', isError: true);
      state = state.copyWith(
        callState: LiveCallState.error,
        error: 'Could not start call: $e',
      );
      await endCall(preserveError: true);
    } finally {
      _startingCall = false;
      if (!state.isSessionActive && !_endingCall) {
        _pendingTexts.clear();
        await _stopAssistantForegroundIfNeeded();
      }
      _flushPendingTexts();
      _pushNativeAssistantState();
    }
  }

  Future<void> _requestGracefulEndCall() async {
    if (_endingCall || !state.isSessionActive) return;
    _armGracefulDisconnect(exitApp: false);
  }

  Future<void> _requestGracefulExitApp() async {
    if (_endingCall) return;
    _armGracefulDisconnect(exitApp: true);
  }

  void _armGracefulDisconnect({required bool exitApp}) {
    _pendingGracefulEnd = true;
    if (exitApp) _pendingGracefulExit = true;
    // If Gemini already spoke its goodbye before calling end_conversation/exit_app,
    // suppress any duplicate second-turn goodbye and disconnect as soon as audio drains.
    if (_modelSpokeInCurrentTurn) {
      _suppressDuplicateGoodbye = true;
      _pendingGracefulEndTurnDone = true;
      if (!_audio.isPlaying.value) {
        _scheduleGracefulDisconnectAfterAudio(
          const Duration(milliseconds: 220),
        );
      } else {
        _scheduleGracefulDisconnectAfterAudio(
          const Duration(milliseconds: 2800),
        );
      }
      return;
    }
    _pendingGracefulEndTurnDone = false;
    _suppressDuplicateGoodbye = false;
    // Safety cap so the call always disconnects even if no goodbye turn arrives.
    _scheduleGracefulDisconnectAfterAudio(const Duration(milliseconds: 4500));
  }

  void _scheduleGracefulDisconnectAfterAudio([
    Duration delay = const Duration(milliseconds: 220),
  ]) {
    _gracefulEndTimer?.cancel();
    _gracefulEndTimer = Timer(delay, () {
      if (_pendingGracefulEnd && !_endingCall) {
        unawaited(_finishGracefulEndOrExit());
      }
    });
  }

  Future<void> _finishGracefulEndOrExit() async {
    final shouldExit = _pendingGracefulExit;
    await endCall();
    if (shouldExit) {
      await SystemNavigator.pop();
    }
  }

  Future<void> endCall({bool preserveError = false}) async {
    if (_endingCall) return;
    _pendingGracefulEnd = false;
    _pendingGracefulExit = false;
    _pendingGracefulEndTurnDone = false;
    _modelSpokeInCurrentTurn = false;
    _suppressDuplicateGoodbye = false;
    _gracefulEndTimer?.cancel();
    _gracefulEndTimer = null;
    _cancelPendingNavigation();
    _endingCall = true;
    _pendingTexts.clear();
    _pendingStartupAudio.clear();
    _pendingStartupAudioEnd = false;
    _userSpokeDuringStartup = false;
    try {
      await _audio.stopRecording();
      _orchestrator?.cancelAllInFlight();
      await _gemini?.disconnect();
      _orchestrator?.dispose();
      _orchestrator = null;
      _serverThinking = false;
      await _audio.clearBuffer();
      await _historyStart;
      _finalizeStoredConversation();
      await _historyQueue;
      if (!preserveError || state.callState != LiveCallState.error) {
        state = state.copyWith(
          callState: LiveCallState.disconnected,
          isThinking: false,
          userCaption: '',
          modelCaption: '',
          clearError: true,
        );
      }
      _newTurnPending = true;
    } finally {
      await _stopAssistantForegroundIfNeeded();
      _pushNativeAssistantState();
      _endingCall = false;
    }
  }

  void toggleMute() {
    _audio.toggleMute();
    if (_audio.isMuted) {
      _gemini?.sendAudioStreamEnd();
    }
    state = state.copyWith(muted: _audio.isMuted);
    _pushNativeAssistantState();
  }

  void sendDoneSpeaking() {
    _gemini?.sendAudioStreamEnd();
  }

  void sendText(String text) {
    final clean = text.trim();
    if (clean.isEmpty || !state.isSessionActive || _endingCall) return;
    _pendingTexts.add(clean);
    _flushPendingTexts();
  }

  void _flushPendingStartupAudio(GeminiLiveService gemini) {
    if (_endingCall || !gemini.isSetupComplete) return;
    if (_pendingStartupAudio.isNotEmpty) {
      AppLogger.log(
        'Session',
        'Flushing ${_pendingStartupAudio.length} startup audio frame(s) to Gemini Live.',
      );
      while (_pendingStartupAudio.isNotEmpty) {
        gemini.sendAudioChunk(_pendingStartupAudio.removeFirst());
      }
    }
    if (_pendingStartupAudioEnd) {
      _pendingStartupAudioEnd = false;
      gemini.sendAudioStreamEnd();
    }
  }

  void _flushPendingTexts() {
    final gemini = _gemini;
    if (_startingCall ||
        _endingCall ||
        gemini == null ||
        !gemini.isSetupComplete) {
      return;
    }

    while (_pendingTexts.isNotEmpty && gemini.sendText(_pendingTexts.first)) {
      final text = _pendingTexts.removeAt(0);
      final turnIndex = state.transcripts.length;
      final entry = TranscriptEntry(
        speaker: Speaker.user,
        text: text,
        timestamp: DateTime.now(),
      );
      state = state.copyWith(
        userCaption: text,
        transcripts: [...state.transcripts, entry],
      );
      _newTurnPending = true;
      _persistTranscriptTurn(turnIndex, entry);
    }
  }

  /// Confirms a staged agent action from an inline UI card and notifies the live session.
  Future<void> confirmPendingAction(String confirmationId) async {
    final orch = _orchestrator;
    if (orch == null) return;
    final result = await orch.resolveConfirmationFromUi(
      confirmationId,
      approved: true,
    );
    if (result == null) return;
    final gemini = _gemini;
    if (gemini != null && gemini.isSetupComplete) {
      final summary = result.userMessage ??
          (result.ok ? 'Action completed.' : 'Action could not be completed.');
      gemini.sendClientContextNote(
        '[Velora system update: User tapped Confirm on screen. Tool observation: ok=${result.ok}, message="$summary". Acknowledge briefly in your persona voice.]',
        requestReply: true,
      );
    }
  }

  /// Cancels a staged agent action from an inline UI card and notifies the live session.
  Future<void> cancelPendingAction(String confirmationId) async {
    final orch = _orchestrator;
    if (orch == null) return;
    final result = await orch.resolveConfirmationFromUi(
      confirmationId,
      approved: false,
    );
    if (result == null) return;
    final gemini = _gemini;
    if (gemini != null && gemini.isSetupComplete) {
      gemini.sendClientContextNote(
        '[Velora system update: User tapped Cancel on screen for the pending action. Acknowledge briefly and move on.]',
        requestReply: true,
      );
    }
  }

  /// Opens the requested OS permission flow and activates pending reminders.
  Future<bool> resolveAgentPermissionAction(String actionType) async {
    final perms = ref.read(permissionCoordinatorProvider);
    var granted = false;
    if (actionType == 'exactAlarmPermission') {
      granted = await perms.requestExactAlarmPermission();
    } else if (actionType == 'notificationPermission') {
      granted = await perms.requestNotificationPermission();
    } else if (actionType == 'contactsPermission') {
      granted = await perms.requestContactsPermission();
    }
    await ref.read(reminderRepositoryProvider).activatePendingPermissionReminders();
    ref.invalidate(toolPermissionStatusProvider);
    return granted;
  }

  Future<void> clearChat() async {
    final restartCall = state.isSessionActive;
    if (restartCall) await endCall();
    _pendingTexts.clear();
    _actionTurnIndex.clear();
    _releaseStoredConversation();
    state = state.copyWith(
      transcripts: const [],
      agentActions: const [],
      isThinking: false,
      userCaption: '',
      modelCaption: '',
      clearConversationId: true,
      clearNotice: true,
    );
    _newTurnPending = true;
    await _historyQueue;
    if (restartCall) await startCall();
  }

  /// Manually interrupts the assistant mid-talking (tap on orb or mic).
  /// Instantly resets local playback buffers, halts the server turn,
  /// triggers haptic feedback, and transitions UI to listening state.
  Future<void> interruptAssistant() async {
    if (!state.isSessionActive) return;
    AppLogger.log('Session', 'Manual interruption triggered by user.');
    unawaited(HapticFeedback.mediumImpact());
    _newTurnPending = true;
    await _audio.clearBuffer();
    _gemini?.sendActivityStart();
    state = state.copyWith(
      isPlaying: false,
      callState: LiveCallState.listening,
    );
  }

  void setAllowInterrupt(bool value) {
    _audio.allowBargeIn = value;
    state = state.copyWith(allowInterrupt: value);
    AppLogger.log('UI', 'Allow interrupting Gemini: $value');
  }

  Future<void> resetCall() async {
    await endCall();
    _actionTurnIndex.clear();
    _releaseStoredConversation();
    state = const SessionState();
  }

  /// Opens a saved chat without starting the microphone. The next call reuses
  /// its row and sends these turns as Gemini's initial conversation history.
  Future<bool> openConversation(int id, {String? replacementPersonaId}) async {
    if (_openingConversation || _startingCall || _endingCall) return false;
    _openingConversation = true;
    try {
      final settings = ref.read(settingsProvider.notifier);
      await settings.ready;
      final repo = ref.read(conversationRepositoryProvider);
      var conversation = await repo.conversationById(id);
      if (conversation == null) {
        throw const ConversationUnavailable();
      }

      Persona resolvePersona(Conversation conversation) {
        final custom = ref.read(settingsProvider).customPersonas;
        final persona = replacementPersonaId == null
            ? ConversationRepository.savedPersona(conversation) ??
                  Persona.findById(conversation.personaId, custom: custom)
            : Persona.findById(replacementPersonaId, custom: custom);
        if (persona == null) {
          throw MissingConversationPersona(conversation.personaName);
        }
        return persona;
      }

      // Resolve availability before interrupting the visible conversation.
      resolvePersona(conversation);
      if (_conversationId == id &&
          state.isSessionActive &&
          replacementPersonaId == null) {
        return true;
      }
      await endCall();
      // endCall flushes streaming turns, including when this is the current chat.
      conversation = await repo.conversationById(id);
      if (conversation == null) throw const ConversationUnavailable();
      final persona = resolvePersona(conversation);
      final messages = await repo.messagesFor(id);
      final voice = VoiceProfile.getById(conversation.voiceId);
      if (conversation.personaSnapshot == null ||
          replacementPersonaId != null ||
          ConversationRepository.savedPersona(conversation) == null) {
        await repo.saveConversationPersona(id, persona);
      }
      await settings.restoreConversationSettings(
        persona: persona,
        voiceId: voice.id,
        language: conversation.language,
      );

      final restoredTranscripts = toTranscriptEntries(messages);
      final restoredActions = <AgentActionRecord>[
        for (final entry in restoredTranscripts) ...entry.actions,
      ];
      _conversationId = id;
      _turnMessageIds
        ..clear()
        ..addEntries([
          for (var i = 0; i < messages.length; i++)
            MapEntry(i, Future<int?>.value(messages[i].id)),
        ]);
      _nextSequence = messages.isEmpty ? 0 : messages.last.sequence + 1;
      _chatStartedAt = conversation.startedAt;
      _callStartedAt = null;
      _callRepo = repo;
      _callPersona = persona;
      _callVoice = voice;
      _callLanguage = conversation.language;
      _actionTurnIndex.clear();
      _newTurnPending = true;
      _greetingPrompt = null;
      state = SessionState(
        transcripts: restoredTranscripts,
        agentActions: restoredActions,
        startedAt: conversation.startedAt,
        conversationId: id,
        notice: voice.id != conversation.voiceId
            ? '${conversation.voiceName} is unavailable. Using ${voice.name} for this chat.'
            : Persona.findById(
                    persona.id,
                    custom: ref.read(settingsProvider).customPersonas,
                  ) ==
                  null
            ? 'Using the saved version of ${persona.name} for this chat.'
            : null,
        allowInterrupt: state.allowInterrupt,
        muted: _audio.isMuted,
      );
      return true;
    } finally {
      _openingConversation = false;
    }
  }

  void _cleanup() {
    _finalizeStoredConversation();
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    _subscriptions.clear();
    _audio.isPlaying.removeListener(_onPlayingChanged);
    _audio.audioLevel.removeListener(_onAudioLevelChanged);
    _orchestrator?.dispose();
    _orchestrator = null;
    _gemini?.dispose();
    _gemini = null;
  }
}
