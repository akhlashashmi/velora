import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/status.dart' as ws_status;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../agent/core/agent_orchestrator.dart';
import 'app_logger.dart';

enum LiveCallState {
  disconnected,
  connecting,
  connected,
  listening,
  speaking,
  error,
}

class TranscriptEvent {
  final bool isUser;
  final String text;
  const TranscriptEvent({required this.isUser, required this.text});
}

class GeminiLiveService {
  static const String _endpoint =
      'wss://generativelanguage.googleapis.com/ws/'
      'google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent';

  static const int _maxReconnects = 20;

  static const String defaultSystemPrompt =
      'You are Velora, a friendly voice assistant inside the Velora app on a live voice call. '
      'Answer exactly what the user just asked, in one to three short spoken '
      'sentences. Be direct and conversational: no lists, no markdown, no '
      'emojis. If the audio is unclear or you did not hear a real question, '
      'ask the user to repeat it. Never invent a question the user did not '
      'ask, and never react to your own voice, echoes or background noise. '
      'Reply in the language the user speaks.';

  String apiKey;
  final String modelId;
  final String voiceName;
  final String systemPrompt;
  final String? thinkingLevel;
  final List<Map<String, dynamic>> functionDeclarations;
  final Iterable<TranscriptEvent> Function()? conversationHistory;
  final WebSocketChannel Function(Uri) _connectSocket;

  /// Enables live transcripts of both sides.
  final bool enableTranscription;

  /// Server VAD: how long silence must last before your turn is considered finished.
  final int silenceDurationMs;
  final int prefixPaddingMs;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _setupTimer;
  Timer? _reconnectTimer;
  Timer? _goAwayTimer;

  final StreamController<LiveCallState> _stateController =
      StreamController<LiveCallState>.broadcast();
  final StreamController<Uint8List> _audioOutputController =
      StreamController<Uint8List>.broadcast();
  final StreamController<void> _interruptionController =
      StreamController<void>.broadcast();
  final StreamController<void> _turnCompleteController =
      StreamController<void>.broadcast();
  final StreamController<void> _setupCompleteController =
      StreamController<void>.broadcast();
  final StreamController<TranscriptEvent> _transcriptController =
      StreamController<TranscriptEvent>.broadcast();
  final StreamController<List<LiveToolCall>> _toolCallController =
      StreamController<List<LiveToolCall>>.broadcast();
  final StreamController<List<String>> _toolCancellationController =
      StreamController<List<String>>.broadcast();
  final StreamController<String> _interactionStatusController =
      StreamController<String>.broadcast();

  LiveCallState _currentState = LiveCallState.disconnected;
  bool _isSetupComplete = false;
  bool _expectsInitialHistory = false;
  bool _audioStreamOpen = false;
  bool _isInterruptedTurn = false;
  bool _wantsConnection = false;
  bool _disposed = false;
  int _generation = 0;
  int _reconnectAttempts = 0;
  String? _resumeHandle;
  String? _lastError;
  String? _lastServerError;
  int _audioBytesSent = 0;
  int _audioBytesReceived = 0;
  final StringBuffer _turnUser = StringBuffer();
  final StringBuffer _turnModel = StringBuffer();

  Stream<LiveCallState> get stateStream => _stateController.stream;
  Stream<Uint8List> get audioOutput => _audioOutputController.stream;
  Stream<void> get onInterrupted => _interruptionController.stream;
  Stream<void> get onTurnComplete => _turnCompleteController.stream;
  Stream<void> get onSetupComplete => _setupCompleteController.stream;
  Stream<TranscriptEvent> get transcripts => _transcriptController.stream;
  Stream<List<LiveToolCall>> get toolCalls => _toolCallController.stream;
  Stream<List<String>> get toolCallCancellations =>
      _toolCancellationController.stream;
  Stream<String> get interactionStatusStream =>
      _interactionStatusController.stream;

  LiveCallState get currentState => _currentState;
  bool get isSetupComplete => _isSetupComplete;
  int get audioBytesSent => _audioBytesSent;
  int get audioBytesReceived => _audioBytesReceived;
  String? get lastError => _lastError;

  GeminiLiveService({
    required this.apiKey,
    this.modelId = 'models/gemini-4-live',
    this.voiceName = 'Ursa',
    this.systemPrompt = defaultSystemPrompt,
    this.thinkingLevel,
    this.functionDeclarations = const [],
    this.conversationHistory,
    this.enableTranscription = true,
    this.silenceDurationMs = 650,
    this.prefixPaddingMs = 300,
    WebSocketChannel Function(Uri)? connectSocket,
  }) : _connectSocket = connectSocket ?? openSocket;

  static WebSocketChannel openSocket(Uri uri) => kIsWeb
      ? WebSocketChannel.connect(uri)
      : IOWebSocketChannel.connect(
          uri,
          pingInterval: const Duration(seconds: 15),
        );

  void _setState(LiveCallState state) {
    if (_disposed || _currentState == state) return;
    _currentState = state;
    _stateController.add(state);
    AppLogger.log('GeminiLive', 'State: ${state.name}');
  }

  void _cancelTimers() {
    _setupTimer?.cancel();
    _setupTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _goAwayTimer?.cancel();
    _goAwayTimer = null;
  }

  Future<void> connect() async {
    if (_disposed) return;
    if (apiKey.trim().isEmpty) {
      _lastError = 'API key is missing. Please provide your Gemini API key.';
      AppLogger.log('GeminiLive', _lastError!, isError: true);
      _setState(LiveCallState.error);
      return;
    }
    if (_wantsConnection) return;

    _wantsConnection = true;
    _resumeHandle = null;
    _reconnectAttempts = 0;
    _audioBytesSent = 0;
    _audioBytesReceived = 0;
    _lastError = null;
    _lastServerError = null;
    _turnUser.clear();
    _turnModel.clear();
    await _openSocket();
  }

  Future<void> _openSocket() async {
    if (_disposed || !_wantsConnection) return;

    final int gen = ++_generation;
    _cancelTimers();
    _isSetupComplete = false;
    _audioStreamOpen = false;
    _lastServerError = null;
    await _closeSocket();
    if (gen != _generation || _disposed || !_wantsConnection) return;

    _setState(LiveCallState.connecting);

    final uri = Uri.parse(
      '$_endpoint?key=${Uri.encodeQueryComponent(apiKey.trim())}',
    );
    final attempt = _reconnectAttempts + 1;
    AppLogger.log(
      'GeminiLive',
      'Connecting to ${uri.host} (attempt $attempt, model $modelId)...',
    );

    try {
      final channel = _connectSocket(uri);
      _channel = channel;

      await channel.ready.timeout(const Duration(seconds: 15));
      if (gen != _generation) return;
      AppLogger.log('GeminiLive', 'WebSocket connected.');

      _subscription = channel.stream.listen(
        (dynamic event) => _onMessage(gen, event),
        onError: (Object error, StackTrace stack) {
          _handleDisconnect(
            gen,
            'Socket error: $error',
            fatal: !_isRetriable(error),
          );
        },
        onDone: () => _onSocketDone(gen, channel),
        cancelOnError: false,
      );

      _sendSetup(gen);
      _setState(LiveCallState.connected);
    } catch (e) {
      _handleDisconnect(gen, 'Connection failed: $e', fatal: !_isRetriable(e));
    }
  }

  void _onSocketDone(int gen, WebSocketChannel channel) {
    if (gen != _generation) return;
    final int? code = channel.closeCode;
    final String reason = channel.closeReason ?? '';
    AppLogger.log(
      'GeminiLive',
      'WebSocket closed. code=$code reason="$reason"',
      isError: code != null && code != 1000,
    );

    final String reasonPart = reason.isEmpty ? '' : ': $reason';
    final String serverPart = _lastServerError == null
        ? ''
        : ' | server said: $_lastServerError';
    final String combined = '$reason ${_lastServerError ?? ''}'.toLowerCase();
    final bool isQuotaOrAuth = _isNonRetriableCloseReason(combined);
    final bool fatal = code == 1007 || code == 1008 || isQuotaOrAuth;
    _handleDisconnect(
      gen,
      'Connection closed (code $code$reasonPart)$serverPart',
      fatal: fatal,
      allowResumeRetry: !isQuotaOrAuth,
    );
  }

  bool _isNonRetriableCloseReason(String lower) {
    const fatalHints = <String>[
      'quota',
      'billing',
      'resource_exhausted',
      'rate limit',
      'too many requests',
      '429',
      'api key',
      'api_key',
      'unauthenticated',
      'unauthorized',
      'permission denied',
      'permission_denied',
      '401',
      '403',
      'model not found',
      'not found for api version',
      'not supported for bidigeneratecontent',
    ];
    return fatalHints.any(lower.contains);
  }

  void _handleDisconnect(
    int gen,
    String reason, {
    bool fatal = false,
    bool allowResumeRetry = true,
  }) {
    if (gen != _generation || _disposed) return;
    _generation++;
    _cancelTimers();
    _isSetupComplete = false;
    unawaited(_closeSocket());

    if (!_wantsConnection) {
      _setState(LiveCallState.disconnected);
      return;
    }

    if (fatal && allowResumeRetry && _resumeHandle != null) {
      AppLogger.log(
        'GeminiLive',
        'Dropping session-resumption handle and retrying.',
      );
      _resumeHandle = null;
      fatal = false;
    }

    _lastError = _explain(reason);
    AppLogger.log('GeminiLive', _lastError!, isError: true);

    if (fatal) {
      _wantsConnection = false;
      _setState(LiveCallState.error);
      return;
    }
    _scheduleReconnect();
  }

  String _explain(String reason) {
    final lower = reason.toLowerCase();
    if (lower.contains('not upgraded to websocket')) {
      return '$reason (the server rejected the connection: check that the '
          'API key is valid and has access to $modelId)';
    }
    return reason;
  }

  void _scheduleReconnect() {
    if (_reconnectAttempts >= _maxReconnects) {
      AppLogger.log(
        'GeminiLive',
        'Giving up after $_maxReconnects reconnect attempts.',
        isError: true,
      );
      _wantsConnection = false;
      _setState(LiveCallState.error);
      return;
    }
    _reconnectAttempts++;
    final int delayMs = math.min(
      5000,
      500 * (1 << math.min(_reconnectAttempts, 4)),
    );
    AppLogger.log(
      'GeminiLive',
      'Reconnecting in ${delayMs}ms (attempt $_reconnectAttempts/$_maxReconnects)...',
    );
    _setState(LiveCallState.connecting);
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(milliseconds: delayMs), () {
      unawaited(_openSocket());
    });
  }

  bool _isRetriable(Object error) {
    if (error is TimeoutException) return true;
    final s = error.toString().toLowerCase();
    if (s.contains('not upgraded to websocket') ||
        s.contains('401') ||
        s.contains('403')) {
      return false;
    }
    const hints = <String>[
      'failed host lookup',
      'host lookup',
      'socketexception',
      'websocketchannelexception',
      'handshake',
      'tlsexception',
      'httpexception',
      'connection reset',
      'reset by peer',
      'connection closed',
      'connection refused',
      'connection timed out',
      'connection abort',
      'timed out',
      'timeout',
      'network',
      'unreachable',
      'no route to host',
      'broken pipe',
      'software caused',
      'os error',
    ];
    return hints.any((h) => s.contains(h));
  }

  Future<void> _closeSocket() async {
    final sub = _subscription;
    final channel = _channel;
    _subscription = null;
    _channel = null;
    try {
      await sub?.cancel();
    } catch (_) {}
    try {
      await channel?.sink
          .close(ws_status.normalClosure)
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  void _sendSetup(int gen) {
    _expectsInitialHistory = _resumeHandle == null &&
        (conversationHistory?.call().isNotEmpty ?? false);
    final setup = <String, dynamic>{
      'model': modelId,
      if (_expectsInitialHistory)
        'historyConfig': {'initialHistoryInClientContent': true},
      'generationConfig': <String, dynamic>{
        'responseModalities': <String>['AUDIO'],
        'speechConfig': <String, dynamic>{
          'voiceConfig': <String, dynamic>{
            'prebuiltVoiceConfig': <String, dynamic>{'voiceName': voiceName},
          },
        },
        if (thinkingLevel != null)
          'thinkingConfig': <String, dynamic>{'thinkingLevel': thinkingLevel},
      },
      'systemInstruction': <String, dynamic>{
        'parts': <Map<String, dynamic>>[
          <String, dynamic>{'text': systemPrompt},
        ],
      },
      if (functionDeclarations.isNotEmpty)
        'tools': <Map<String, dynamic>>[
          <String, dynamic>{'functionDeclarations': functionDeclarations},
        ],
      'realtimeInputConfig': <String, dynamic>{
        'automaticActivityDetection': <String, dynamic>{
          'disabled': false,
          'startOfSpeechSensitivity': 'START_SENSITIVITY_HIGH',
          'endOfSpeechSensitivity': 'END_SENSITIVITY_LOW',
          'silenceDurationMs': silenceDurationMs,
          'prefixPaddingMs': prefixPaddingMs,
        },
        'activityHandling': 'START_OF_ACTIVITY_INTERRUPTS',
      },
      'contextWindowCompression': <String, dynamic>{
        'slidingWindow': <String, dynamic>{},
      },
      'sessionResumption': _resumeHandle == null
          ? <String, dynamic>{}
          : <String, dynamic>{'handle': _resumeHandle},
      if (enableTranscription) 'inputAudioTranscription': <String, dynamic>{},
      if (enableTranscription) 'outputAudioTranscription': <String, dynamic>{},
    };

    final payload = jsonEncode(<String, dynamic>{'setup': setup});
    final preview = payload.length > 700
        ? '${payload.substring(0, 700)}...'
        : payload;
    AppLogger.log('GeminiLive', 'Sending setup: $preview');
    _sendJson(<String, dynamic>{'setup': setup});

    _setupTimer?.cancel();
    _setupTimer = Timer(const Duration(seconds: 12), () {
      _handleDisconnect(
        gen,
        'Timed out waiting for the server to accept the session setup',
      );
    });
  }

  bool _sendJson(Map<String, dynamic> message) {
    final channel = _channel;
    if (channel == null) return false;
    try {
      channel.sink.add(jsonEncode(message));
      return true;
    } catch (e) {
      AppLogger.log('GeminiLive', 'Send failed: $e', isError: true);
      return false;
    }
  }

  /// Sends a chunk of 16 kHz, 16-bit, mono, little-endian PCM from the mic.
  void sendAudioChunk(Uint8List pcm16k) {
    if (!_isSetupComplete || pcm16k.isEmpty) return;
    final ok = _sendJson(<String, dynamic>{
      'realtimeInput': <String, dynamic>{
        'audio': <String, dynamic>{
          'data': base64Encode(pcm16k),
          'mimeType': 'audio/pcm;rate=16000',
        },
      },
    });
    if (ok) {
      _audioStreamOpen = true;
      _audioBytesSent += pcm16k.length;
    }
  }

  /// Tells the server the mic stream has paused / the user is done speaking.
  void sendAudioStreamEnd() {
    if (!_isSetupComplete || !_audioStreamOpen) return;
    AppLogger.log('GeminiLive', 'Sending audioStreamEnd (finalize user turn).');
    final sent = _sendJson(<String, dynamic>{
      'realtimeInput': <String, dynamic>{'audioStreamEnd': true},
    });
    if (sent) _audioStreamOpen = false;
  }

  /// Manually signals to the server that user activity (voice or tap) has begun.
  /// When activityHandling is START_OF_ACTIVITY_INTERRUPTS, the server cancels
  /// current model generation and halts outgoing audio immediately.
  void sendActivityStart() {
    if (!_isSetupComplete) return;
    _isInterruptedTurn = true;
    _interruptionController.add(null);
    _setState(LiveCallState.listening);
    AppLogger.log('GeminiLive', 'Sending activityStart (manual interrupt signal).');
    _sendJson(<String, dynamic>{
      'realtimeInput': <String, dynamic>{
        'activityStart': <String, dynamic>{},
      },
    });
  }

  /// Sends a text prompt (documented `realtimeInput.text` path).
  bool sendText(String text) {
    if (!_isSetupComplete) {
      AppLogger.log(
        'GeminiLive',
        'Cannot send text: session not ready yet',
        isError: true,
      );
      return false;
    }
    _isInterruptedTurn = false;
    AppLogger.log('GeminiLive', 'Sending text: "$text"');
    return _sendJson(<String, dynamic>{
      'realtimeInput': <String, dynamic>{'text': text},
    });
  }

  /// Sends a silent system/context note into the live session (e.g. when the user
  /// confirms or cancels an action via UI tap) without adding a fake user transcript.
  bool sendClientContextNote(String note, {bool requestReply = true}) {
    if (!_isSetupComplete || note.trim().isEmpty) return false;
    AppLogger.log('GeminiLive', 'Sending clientContextNote: "$note"');
    return _sendJson(<String, dynamic>{
      'clientContent': <String, dynamic>{
        'turns': <Map<String, dynamic>>[
          <String, dynamic>{
            'role': 'user',
            'parts': <Map<String, dynamic>>[
              <String, dynamic>{'text': note},
            ],
          },
        ],
        'turnComplete': requestReply,
      },
    });
  }

  /// Sends function responses back to Gemini Live inside a `toolResponse` frame.
  bool sendToolResponses(List<Map<String, dynamic>> functionResponses) {
    if (!_isSetupComplete || functionResponses.isEmpty) return false;
    AppLogger.log(
      'GeminiLive',
      'Sending toolResponse (${functionResponses.length} item(s))',
    );
    return _sendJson(<String, dynamic>{
      'toolResponse': <String, dynamic>{
        'functionResponses': functionResponses,
      },
    });
  }

  void _onMessage(int gen, dynamic event) {
    if (gen != _generation) return;

    Map<String, dynamic> json;
    try {
      final String text = event is String
          ? event
          : utf8.decode(event as List<int>);
      final dynamic decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) return;
      json = decoded;
    } catch (e) {
      AppLogger.log(
        'GeminiLive',
        'Could not parse server message: $e',
        isError: true,
      );
      return;
    }

    try {
      _dispatch(gen, json);
    } catch (e) {
      AppLogger.log(
        'GeminiLive',
        'Error handling server message: $e',
        isError: true,
      );
    }
  }

  void _dispatch(int gen, Map<String, dynamic> json) {
    final dynamic err = json['error'];
    if (err != null) {
      final String message = err is Map
          ? (err['message']?.toString() ?? err.toString())
          : err.toString();
      _lastServerError = message;
      AppLogger.log('GeminiLive', 'SERVER ERROR: $message', isError: true);
    }

    if (json.containsKey('setupComplete')) _onSetupComplete(gen);

    final dynamic serverContent = json['serverContent'];
    if (serverContent is Map) {
      _onServerContent(Map<String, dynamic>.from(serverContent));
    }

    final dynamic resumption = json['sessionResumptionUpdate'];
    if (resumption is Map) _onResumptionUpdate(resumption);

    final dynamic goAway = json['goAway'];
    if (goAway is Map) _onGoAway(gen, goAway);

    final dynamic interactionStatus = json['interactionStatus'];
    if (interactionStatus is String && interactionStatus.isNotEmpty) {
      _interactionStatusController.add(interactionStatus);
    }

    final dynamic toolCall = json['toolCall'];
    if (toolCall is Map) {
      final rawCalls = toolCall['functionCalls'];
      if (rawCalls is List && rawCalls.isNotEmpty) {
        final calls = <LiveToolCall>[
          for (final item in rawCalls)
            if (item is Map) LiveToolCall.fromJson(item),
        ];
        if (calls.isNotEmpty && !_toolCallController.isClosed) {
          AppLogger.log(
            'GeminiLive',
            'Received ${calls.length} toolCall(s): ${calls.map((c) => c.name).join(", ")}',
          );
          _toolCallController.add(calls);
        }
      }
    }

    final dynamic cancellation = json['toolCallCancellation'];
    if (cancellation is Map) {
      final rawIds = cancellation['ids'];
      if (rawIds is List && rawIds.isNotEmpty) {
        final ids = [
          for (final id in rawIds)
            if (id is String && id.isNotEmpty) id,
        ];
        if (ids.isNotEmpty && !_toolCancellationController.isClosed) {
          AppLogger.log(
            'GeminiLive',
            'Received toolCallCancellation for ids=${ids.join(", ")}',
          );
          _toolCancellationController.add(ids);
        }
      }
    }
  }

  void _onSetupComplete(int gen) {
    if (_isSetupComplete) return;

    if (_expectsInitialHistory) {
      // Finish the initial history before enabling realtime input. This
      // turnComplete ends the history upload without requesting a reply.
      final sent = _sendJson({
        'clientContent': {
          'turns': [
            for (final entry in conversationHistory!())
              {
                'role': entry.isUser ? 'user' : 'model',
                'parts': [{'text': entry.text}],
              },
          ],
          'turnComplete': true,
        },
      });
      if (!sent) {
        _handleDisconnect(gen, 'Could not restore conversation history');
        return;
      }
    }

    _setupTimer?.cancel();
    _setupTimer = null;
    _isSetupComplete = true;
    _reconnectAttempts = 0;
    _lastError = null;
    AppLogger.log('GeminiLive', 'Setup complete - session ready.');
    _setupCompleteController.add(null);
    _setState(LiveCallState.listening);
  }

  void _onResumptionUpdate(Map<dynamic, dynamic> update) {
    if (update['resumable'] == true) {
      final dynamic handle = update['newHandle'];
      if (handle is String && handle.isNotEmpty) _resumeHandle = handle;
    }
  }

  void _onGoAway(int gen, Map<dynamic, dynamic> goAway) {
    final String raw = goAway['timeLeft']?.toString() ?? '';
    final double seconds = double.tryParse(raw.replaceAll('s', '')) ?? 10.0;
    final int waitMs = math.max(0, ((seconds - 3) * 1000).round());
    AppLogger.log(
      'GeminiLive',
      'Server announced disconnect (timeLeft=$raw). Reconnecting in ${waitMs}ms with the saved session handle.',
    );
    _goAwayTimer?.cancel();
    _goAwayTimer = Timer(Duration(milliseconds: waitMs), () {
      if (gen != _generation || !_wantsConnection || _disposed) return;
      _reconnectAttempts = 0;
      unawaited(_openSocket());
    });
  }

  void _onServerContent(Map<String, dynamic> content) {
    final bool interrupted = content['interrupted'] == true;

    if (interrupted) {
      _isInterruptedTurn = true;
      AppLogger.log(
        'GeminiLive',
        'Interrupted by user speech - clearing playback queue.',
      );
      _flushTurnLog('Turn interrupted');
      _interruptionController.add(null);
      _setState(LiveCallState.listening);
    }

    final dynamic inputTr = content['inputTranscription'];
    if (inputTr is Map && inputTr['text'] is String) {
      final String t = inputTr['text'] as String;
      if (t.isNotEmpty) {
        _turnUser.write(t);
        _transcriptController.add(TranscriptEvent(isUser: true, text: t));
      }
    }

    final dynamic outputTr = content['outputTranscription'];
    if (outputTr is Map && outputTr['text'] is String) {
      final String t = outputTr['text'] as String;
      if (t.isNotEmpty) {
        _turnModel.write(t);
        _transcriptController.add(TranscriptEvent(isUser: false, text: t));
      }
    }

    final dynamic modelTurn = content['modelTurn'];
    // If turn was interrupted, discard any remaining or in-flight model audio chunks
    if (!interrupted && !_isInterruptedTurn && modelTurn is Map) {
      final dynamic parts = modelTurn['parts'];
      if (parts is List) {
        for (final dynamic part in parts) {
          if (part is! Map) continue;

          final dynamic inline = part['inlineData'];
          if (inline is Map && inline['data'] is String) {
            final String mime = inline['mimeType']?.toString() ?? '';
            if (mime.isEmpty || mime.startsWith('audio/')) {
              final Uint8List bytes = base64Decode(inline['data'] as String);
              _audioBytesReceived += bytes.length;
              _setState(LiveCallState.speaking);
              _audioOutputController.add(bytes);
            }
          }

          final dynamic text = part['text'];
          if (text is String && text.trim().isNotEmpty) {
            final String shown = text.length > 160
                ? '${text.substring(0, 160)}...'
                : text;
            AppLogger.log('GeminiLive', 'Model text part: "$shown"');
          }
        }
      }
    }

    if (content['turnComplete'] == true) {
      _isInterruptedTurn = false;
      _flushTurnLog('Turn complete');
      _turnCompleteController.add(null);
      _setState(LiveCallState.listening);
    }
  }

  void _flushTurnLog(String label) {
    final String user = _turnUser.toString().trim();
    final String model = _turnModel.toString().trim();
    _turnUser.clear();
    _turnModel.clear();
    if (user.isEmpty && model.isEmpty) {
      AppLogger.log('GeminiLive', label);
    } else {
      AppLogger.log('GeminiLive', '$label | USER: "$user" | GEMINI: "$model"');
    }
  }

  Future<void> disconnect() async {
    AppLogger.log('GeminiLive', 'Disconnecting session...');
    _wantsConnection = false;
    _generation++;
    _isSetupComplete = false;
    _resumeHandle = null;
    _cancelTimers();
    await _closeSocket();
    _setState(LiveCallState.disconnected);
  }

  void dispose() {
    if (_disposed) return;
    _wantsConnection = false;
    _generation++;
    _cancelTimers();
    unawaited(_closeSocket());
    _disposed = true;
    _stateController.close();
    _audioOutputController.close();
    _interruptionController.close();
    _turnCompleteController.close();
    _setupCompleteController.close();
    _transcriptController.close();
    _toolCallController.close();
    _toolCancellationController.close();
    _interactionStatusController.close();
  }
}
