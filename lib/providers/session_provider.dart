import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/session_state.dart';
import 'settings_provider.dart';
import 'voice_provider.dart';
import '../services/app_logger.dart';
import '../services/audio_service.dart';
import '../services/gemini_live_service.dart';
import '../services/persona_builder.dart';

final sessionProvider = NotifierProvider<SessionNotifier, SessionState>(() {
  return SessionNotifier();
});

class SessionNotifier extends Notifier<SessionState> {
  late final AudioService _audio;
  GeminiLiveService? _gemini;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  bool _startingCall = false;
  bool _newTurnPending = true;

  @override
  SessionState build() {
    _audio = ref.read(audioServiceProvider);
    _audio.isPlaying.addListener(_onPlayingChanged);
    ref.onDispose(() {
      _cleanup();
    });
    return const SessionState();
  }

  void _onPlayingChanged() {
    state = state.copyWith(
      isPlaying: _audio.isPlaying.value,
      audioBytesSent: _gemini?.audioBytesSent ?? 0,
      audioBytesReceived: _gemini?.audioBytesReceived ?? 0,
    );
  }

  void _wireGemini(GeminiLiveService gemini) {
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    _subscriptions.clear();

    _subscriptions.add(
      gemini.stateStream.listen((callState) {
        state = state.copyWith(
          callState: callState,
          error: gemini.lastError,
          audioBytesSent: gemini.audioBytesSent,
          audioBytesReceived: gemini.audioBytesReceived,
        );
      }),
    );

    _subscriptions.add(gemini.audioOutput.listen(_audio.playPcmChunk));

    _subscriptions.add(
      gemini.onInterrupted.listen((_) {
        unawaited(_audio.clearBuffer());
        _newTurnPending = true;
        unawaited(HapticFeedback.lightImpact());
        state = state.copyWith(
          isPlaying: false,
          callState: LiveCallState.listening,
        );
      }),
    );

    _subscriptions.add(
      gemini.onTurnComplete.listen((_) {
        _newTurnPending = true;
      }),
    );

    _subscriptions.add(gemini.transcripts.listen(_onTranscript));
  }

  void _onTranscript(TranscriptEvent event) {
    // Ignore internal automatic prompts if emitted
    if (event.text.contains("Please greet me") ||
        event.text.contains("Hello! Please") ||
        event.text.contains("introduce yourself")) {
      return;
    }

    // Clean any markdown formatting marks (*, _, `, #, ~) so text displays naturally
    String cleanChunk = event.text
        .replaceAll(RegExp(r'[\*\_`#~]'), '')
        .replaceAll(RegExp(r'\s+'), ' ');

    if (cleanChunk.trim().isEmpty) return;

    final speaker = event.isUser ? Speaker.user : Speaker.assistant;
    final newEntries = List<TranscriptEntry>.from(state.transcripts);

    if (newEntries.isNotEmpty && newEntries.last.speaker == speaker && !_newTurnPending) {
      // Append chunk to current speaker's active turn
      final last = newEntries.removeLast();
      newEntries.add(
        TranscriptEntry(
          speaker: speaker,
          text: last.text + cleanChunk,
          timestamp: last.timestamp,
        ),
      );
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
  }

  Future<void> startCall() async {
    if (_startingCall || state.isSessionActive) return;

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
    final systemPrompt = PersonaBuilder.buildSystemInstruction(voice, persona, language);

    _startingCall = true;
    state = state.copyWith(
      callState: LiveCallState.connecting,
      startedAt: DateTime.now(),
      clearError: true,
      userCaption: '',
      modelCaption: '',
    );
    _newTurnPending = true;

    try {
      final status = await Permission.microphone.request();
      if (!status.isGranted) {
        state = state.copyWith(
          callState: LiveCallState.error,
          error: 'Microphone permission is required for voice calling.',
        );
        if (status.isPermanentlyDenied) await openAppSettings();
        return;
      }

      await _audio.initAudio();
      _audio.allowBargeIn = state.allowInterrupt;

      final gemini = GeminiLiveService(
        apiKey: apiKey,
        modelId: 'models/gemini-3.8-live',
        voiceName: voice.name,
        systemPrompt: systemPrompt,
      );
      _gemini = gemini;
      _wireGemini(gemini);

      await gemini.connect();
      if (state.callState == LiveCallState.disconnected) {
        await gemini.disconnect();
        return;
      }
      if (gemini.currentState == LiveCallState.error) {
        state = state.copyWith(
          callState: LiveCallState.error,
          error: gemini.lastError ?? 'Failed to connect to Gemini Live.',
        );
        return;
      }
      
      // Await server setup confirmation before sending initial prompt
      if (!gemini.isSetupComplete) {
        try {
          await gemini.onSetupComplete.first.timeout(const Duration(seconds: 10));
        } catch (_) {}
      }

      if (state.callState == LiveCallState.disconnected) {
        await gemini.disconnect();
        return;
      }

      // Trigger the assistant to greet the user first in their specific persona role
      gemini.sendText(
        "Hello! Please introduce yourself warmly and briefly in 1 or 2 spoken sentences as ${persona.name}.",
      );

      if (_audio.isAudioSupported) {
        await _audio.startRecording(
          gemini.sendAudioChunk,
          onGateClosed: gemini.sendAudioStreamEnd,
        );
      } else {
        AppLogger.log(
          'UI',
          'Audio not supported on this platform. Use console for text.',
          isError: true,
        );
      }
    } catch (e) {
      AppLogger.log('UI', 'Could not start the call: $e', isError: true);
      await _gemini?.disconnect();
      state = state.copyWith(
        callState: LiveCallState.error,
        error: 'Could not start call: $e',
      );
    } finally {
      _startingCall = false;
    }
  }

  Future<void> endCall() async {
    await _audio.stopRecording();
    await _gemini?.disconnect();
    await _audio.clearBuffer();
    state = state.copyWith(
      callState: LiveCallState.disconnected,
      userCaption: '',
      modelCaption: '',
    );
    _newTurnPending = true;
  }

  void toggleMute() {
    _audio.toggleMute();
    if (_audio.isMuted) {
      _gemini?.sendAudioStreamEnd();
    }
    state = state.copyWith(muted: _audio.isMuted);
  }

  void sendDoneSpeaking() {
    _gemini?.sendAudioStreamEnd();
  }

  void sendText(String text) {
    if (text.trim().isEmpty) return;
    final clean = text.trim();

    // Immediately reflect typed user input in conversation transcript
    final newEntries = List<TranscriptEntry>.from(state.transcripts);
    newEntries.add(
      TranscriptEntry(
        speaker: Speaker.user,
        text: clean,
        timestamp: DateTime.now(),
      ),
    );
    state = state.copyWith(
      userCaption: clean,
      transcripts: newEntries,
    );
    _newTurnPending = true;

    _gemini?.sendText(clean);
  }

  void clearChat() {
    state = state.copyWith(
      transcripts: const [],
      userCaption: '',
      modelCaption: '',
    );
    _newTurnPending = true;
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
    state = const SessionState();
  }

  void _cleanup() {
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    _subscriptions.clear();
    _audio.isPlaying.removeListener(_onPlayingChanged);
    _gemini?.dispose();
    _gemini = null;
  }
}
