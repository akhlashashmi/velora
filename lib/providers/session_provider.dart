import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../agent/agent_providers.dart';
import '../agent/core/agent_orchestrator.dart';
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
  final List<String> _pendingTexts = [];
  bool _startingCall = false;
  bool _endingCall = false;
  bool _openingConversation = false;
  bool _newTurnPending = true;
  String? _greetingPrompt;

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
  Future<int?>? _activeMessage;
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
    ref.onDispose(() {
      _cleanup();
    });
    return const SessionState();
  }

  void _onAudioLevelChanged() {
    if (_activeAssistantInvocationId == null || !state.isSessionActive) return;
    final now = DateTime.now();
    if (now.difference(_lastNativeAudioSync).inMilliseconds < 80) return;
    _lastNativeAudioSync = now;
    _pushNativeAssistantState();
  }

  void _onPlayingChanged() {
    state = state.copyWith(
      isPlaying: _audio.isPlaying.value,
      audioBytesSent: _gemini?.audioBytesSent ?? 0,
      audioBytesReceived: _gemini?.audioBytesReceived ?? 0,
    );
    _pushNativeAssistantState();
  }

  void _pushNativeAssistantState() {
    if (!ref.mounted) return;
    final id = _activeAssistantInvocationId;
    if (!_isAssistantOriginated && id == null) return;
    final personaName =
        _callPersona?.name ?? ref.read(selectedPersonaProvider).name;
    final voiceName = _callVoice?.name ?? ref.read(selectedVoiceProvider).name;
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

    _subscriptions.add(gemini.audioOutput.listen(_audio.playPcmChunk));

    _subscriptions.add(
      gemini.onSetupComplete.listen((_) {
        _flushPendingTexts();
        _orchestrator?.flushPendingResponses();
      }),
    );

    _subscriptions.add(
      gemini.onInterrupted.listen((_) {
        unawaited(_audio.clearBuffer());
        _orchestrator?.cancelAllInFlight();
        _serverThinking = false;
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
          state = state.copyWith(agentActions: actions);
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
      // Append chunk to current speaker's active turn
      final last = newEntries.removeLast();
      final merged = last.text + cleanChunk;
      newEntries.add(
        TranscriptEntry(
          speaker: speaker,
          text: merged,
          timestamp: last.timestamp,
        ),
      );
      _updateStoredTurn(merged);
    } else {
      // Start a fresh turn for this speaker
      newEntries.add(
        TranscriptEntry(
          speaker: speaker,
          text: cleanChunk,
          timestamp: DateTime.now(),
        ),
      );
      _newTurnPending = false;
      _storeNewTurn(speaker, cleanChunk);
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

  // ---- Conversation history persistence -------------------------------------

  void _beginCallRecording(
    VoiceProfile voice,
    Persona persona,
    String language,
    DateTime startedAt,
  ) {
    _activeMessage = null;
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
      _activeMessage = null;
      _nextSequence = 0;
      for (final entry in state.transcripts) {
        await repo.appendMessage(
          conversationId: _conversationId!,
          speaker: entry.speaker,
          content: entry.text,
          timestamp: entry.timestamp,
          sequence: _nextSequence++,
        );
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

  void _storeNewTurn(Speaker speaker, String content) {
    final conversationId = _conversationId;
    final repo = _resolveRepo();
    if (conversationId == null || repo == null) return;

    final sequence = _nextSequence++;
    final timestamp = DateTime.now();
    final inserted = Completer<int?>();
    _activeMessage = inserted.future;
    _enqueueHistory('record turn', () async {
      try {
        inserted.complete(
          await repo.appendMessage(
            conversationId: conversationId,
            speaker: speaker,
            content: content,
            timestamp: timestamp,
            sequence: sequence,
          ),
        );
      } catch (_) {
        inserted.complete(null);
        rethrow;
      }
    });
  }

  void _updateStoredTurn(String content) {
    if (_conversationId == null) return;
    final repo = _resolveRepo();
    if (repo == null) return;
    final message = _activeMessage;
    _enqueueHistory('update turn', () async {
      final messageId = await message;
      if (messageId == null) return;
      await repo.updateMessageContent(messageId: messageId, content: content);
    });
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
    _activeMessage = null;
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

    final systemPrompt = PersonaBuilder.buildSystemInstruction(
      voice,
      persona,
      language,
      toolsEnabled: declarations.isNotEmpty,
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
        conversationHistory: () => state.transcripts.map(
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
        conversationId: _conversationId,
        personaId: persona.id,
      );
      _gemini?.dispose();
      _gemini = gemini;
      _wireGemini(gemini);

      await gemini.connect();
      if (_endingCall) return;
      if (invocationId != null && _latestInvocationId != invocationId) {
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
      if (_endingCall || !gemini.isSetupComplete) return;
      if (invocationId != null && _latestInvocationId != invocationId) {
        await gemini.disconnect();
        return;
      }

      // Register the conversation before the first turn can arrive.
      _historyStart = _startConversationRecord();
      await _historyStart;
      if (_endingCall || !state.isSessionActive) {
        _finalizeStoredConversation();
        return;
      }

      if (sendGreeting &&
          state.transcripts.isEmpty &&
          _pendingTexts.isEmpty &&
          gemini.isSetupComplete) {
        final greetingPrompt =
            'Hello! Please introduce yourself warmly and briefly in 1 or 2 spoken sentences as ${persona.name}.';
        _greetingPrompt = greetingPrompt;
        gemini.sendText(greetingPrompt);
      }

      if (_audio.isAudioSupported) {
        await _audio.startRecording(
          gemini.sendAudioChunk,
          onGateClosed: gemini.sendAudioStreamEnd,
        );
        if (_endingCall || !state.isSessionActive) await _audio.stopRecording();
      } else {
        AppLogger.log(
          'UI',
          'Audio not supported on this platform. Use console for text.',
          isError: true,
        );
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

  Future<void> endCall({bool preserveError = false}) async {
    if (_endingCall) return;
    _endingCall = true;
    _pendingTexts.clear();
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
      state = state.copyWith(
        userCaption: text,
        transcripts: [
          ...state.transcripts,
          TranscriptEntry(
            speaker: Speaker.user,
            text: text,
            timestamp: DateTime.now(),
          ),
        ],
      );
      _newTurnPending = true;
      _storeNewTurn(Speaker.user, text);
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
    }
    await ref.read(reminderRepositoryProvider).activatePendingPermissionReminders();
    ref.invalidate(toolPermissionStatusProvider);
    return granted;
  }

  Future<void> clearChat() async {
    final restartCall = state.isSessionActive;
    if (restartCall) await endCall();
    _pendingTexts.clear();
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

      _conversationId = id;
      _activeMessage = null;
      _nextSequence = messages.isEmpty ? 0 : messages.last.sequence + 1;
      _chatStartedAt = conversation.startedAt;
      _callStartedAt = null;
      _callRepo = repo;
      _callPersona = persona;
      _callVoice = voice;
      _callLanguage = conversation.language;
      _newTurnPending = true;
      _greetingPrompt = null;
      state = SessionState(
        transcripts: toTranscriptEntries(messages),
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
