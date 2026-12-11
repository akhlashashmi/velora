import '../agent/core/agent_orchestrator.dart';
import '../services/gemini_live_service.dart';

export '../agent/core/agent_orchestrator.dart'
    show AgentActionRecord, AgentActionStatus;
export '../services/gemini_live_service.dart'
    show LiveCallState, TranscriptEvent;

enum Speaker { user, assistant }

class TranscriptEntry {
  final Speaker speaker;
  final String text;
  final DateTime timestamp;
  final List<AgentActionRecord> actions;

  const TranscriptEntry({
    required this.speaker,
    required this.text,
    required this.timestamp,
    this.actions = const [],
  });

  TranscriptEntry copyWith({
    String? text,
    List<AgentActionRecord>? actions,
  }) {
    return TranscriptEntry(
      speaker: speaker,
      text: text ?? this.text,
      timestamp: timestamp,
      actions: actions ?? this.actions,
    );
  }
}

/// Visual phase for the glowing orb and status header.
enum SessionPhase {
  idle,
  connecting,
  listening,
  userSpeaking,
  thinking,
  speaking,
  ended,
  error,
}

class SessionState {
  final LiveCallState callState;
  final bool isPlaying;
  final bool isThinking;
  final bool muted;
  final bool allowInterrupt;
  final String userCaption;
  final String modelCaption;
  final String? error;
  final String? notice;
  final List<TranscriptEntry> transcripts;
  final List<AgentActionRecord> agentActions;
  final int audioBytesSent;
  final int audioBytesReceived;
  final DateTime? startedAt;
  final int? conversationId;

  const SessionState({
    this.callState = LiveCallState.disconnected,
    this.isPlaying = false,
    this.isThinking = false,
    this.muted = false,
    this.allowInterrupt = true,
    this.userCaption = '',
    this.modelCaption = '',
    this.error,
    this.notice,
    this.transcripts = const [],
    this.agentActions = const [],
    this.audioBytesSent = 0,
    this.audioBytesReceived = 0,
    this.startedAt,
    this.conversationId,
  });

  bool get isSessionActive =>
      callState != LiveCallState.disconnected &&
      callState != LiveCallState.error;

  bool get isSpeaking => callState == LiveCallState.speaking || isPlaying;
  bool get isListening => callState == LiveCallState.listening && !isPlaying;

  TranscriptEntry? get lastTranscript =>
      transcripts.isEmpty ? null : transcripts.last;

  SessionPhase get phase {
    switch (callState) {
      case LiveCallState.disconnected:
        return SessionPhase.idle;
      case LiveCallState.connecting:
      case LiveCallState.connected:
        return SessionPhase.connecting;
      case LiveCallState.listening:
        if (isPlaying) return SessionPhase.speaking;
        return isThinking ? SessionPhase.thinking : SessionPhase.listening;
      case LiveCallState.speaking:
        return SessionPhase.speaking;
      case LiveCallState.error:
        return SessionPhase.error;
    }
  }

  SessionState copyWith({
    LiveCallState? callState,
    bool? isPlaying,
    bool? isThinking,
    bool? muted,
    bool? allowInterrupt,
    String? userCaption,
    String? modelCaption,
    String? error,
    String? notice,
    List<TranscriptEntry>? transcripts,
    List<AgentActionRecord>? agentActions,
    int? audioBytesSent,
    int? audioBytesReceived,
    DateTime? startedAt,
    int? conversationId,
    bool clearConversationId = false,
    bool clearError = false,
    bool clearNotice = false,
  }) {
    return SessionState(
      callState: callState ?? this.callState,
      isPlaying: isPlaying ?? this.isPlaying,
      isThinking: isThinking ?? this.isThinking,
      muted: muted ?? this.muted,
      allowInterrupt: allowInterrupt ?? this.allowInterrupt,
      userCaption: userCaption ?? this.userCaption,
      modelCaption: modelCaption ?? this.modelCaption,
      error: clearError ? null : (error ?? this.error),
      notice: clearNotice ? null : (notice ?? this.notice),
      transcripts: transcripts ?? this.transcripts,
      agentActions: agentActions ?? this.agentActions,
      audioBytesSent: audioBytesSent ?? this.audioBytesSent,
      audioBytesReceived: audioBytesReceived ?? this.audioBytesReceived,
      startedAt: startedAt ?? this.startedAt,
      conversationId: clearConversationId
          ? null
          : conversationId ?? this.conversationId,
    );
  }
}
