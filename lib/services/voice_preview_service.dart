import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/live_model.dart';
import '../models/voice_profile.dart';
import 'app_logger.dart';
import 'audio_service.dart';
import 'gemini_live_service.dart';

final voicePreviewServiceProvider = Provider<VoicePreviewService>((ref) {
  final service = VoicePreviewService(ref.read(audioServiceProvider));
  ref.onDispose(service.dispose);
  return service;
});

/// Plays a short Live-model sample through the shared PCM output.
/// It has its own socket and never records audio or writes conversation history.
class VoicePreviewService extends ChangeNotifier {
  VoicePreviewService(
    this._audio, {
    WebSocketChannel Function(Uri)? connectSocket,
  }) : _connectSocket = connectSocket ?? GeminiLiveService.openSocket {
    _audio.isPlaying.addListener(_onPlaybackChanged);
  }

  final AudioService _audio;
  final WebSocketChannel Function(Uri) _connectSocket;
  GeminiLiveService? _gemini;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Future<void> _operations = Future<void>.value();
  Timer? _timeout;
  int _request = 0;
  bool _disposed = false;
  bool _ownsPlayback = false;
  bool _receivedAudio = false;
  bool _turnComplete = false;
  String? _voiceId;
  bool _loading = false;
  String? _error;

  String? get voiceId => _voiceId;
  bool get loading => _loading;
  String? get error => _error;

  Future<void> play({
    required VoiceProfile voice,
    required String apiKey,
    required String language,
    String? modelId,
  }) {
    if (_disposed) return Future<void>.value();
    final request = ++_request;
    _voiceId = voice.id;
    _loading = true;
    _error = null;
    _turnComplete = false;
    _gemini?.dispose();
    notifyListeners();

    _operations = _operations.then((_) async {
      await _release();
      if (_disposed || request != _request) return;
      try {
        if (apiKey.trim().isEmpty) {
          throw StateError('Add your Gemini API key to preview voices.');
        }
        await _audio.initAudio();
        if (_disposed || request != _request) return;
        if (!_audio.isAudioSupported) {
          throw UnsupportedError(
            'Voice playback is unavailable on this device.',
          );
        }
        _ownsPlayback = true;
        _receivedAudio = false;
        _turnComplete = false;
        final sample = language.toLowerCase().contains('urdu')
            ? 'سلام! یہ میری آواز کا ایک نمونہ ہے۔ آئیے، کچھ بات کرتے ہیں۔'
            : 'Hi! This is a sample of my voice. Let’s talk whenever you’re ready.';
        final gemini = GeminiLiveService(
          apiKey: apiKey,
          modelId: modelId ?? LiveModelOption.gemini4Live.apiModelId,
          voiceName: voice.geminiVoiceName,
          enableTranscription: false,
          systemPrompt:
              'Read the supplied line once, exactly as written, '
              'in a natural conversational voice. Then stop.',
          connectSocket: _connectSocket,
        );
        _gemini = gemini;
        _subscriptions.add(
          gemini.onSetupComplete.listen((_) {
            if (request == _request) gemini.sendText(sample);
          }),
        );
        _subscriptions.add(
          gemini.audioOutput.listen((chunk) {
            if (request != _request) return;
            _receivedAudio = true;
            _loading = false;
            _audio.playPcmChunk(chunk);
            notifyListeners();
          }),
        );
        _subscriptions.add(
          gemini.stateStream.listen((state) {
            if (request != _request) return;
            if (state == LiveCallState.error ||
                (state == LiveCallState.disconnected && !_turnComplete)) {
              _fail(
                request,
                gemini.lastError ?? 'Could not load this voice preview.',
              );
            }
          }),
        );
        _subscriptions.add(
          gemini.onTurnComplete.listen((_) {
            if (request != _request) return;
            _turnComplete = true;
            if (!_receivedAudio) {
              _fail(request, 'Gemini returned no audio. Try this voice again.');
              return;
            }
            // Close the preview connection while queued speech finishes playing.
            gemini.dispose();
            _onPlaybackChanged();
          }),
        );
        _timeout = Timer(const Duration(seconds: 25), () {
          _fail(request, 'Voice preview timed out. Please try again.');
        });
        unawaited(gemini.connect());
      } catch (error) {
        _fail(request, error);
      }
    });
    return _operations;
  }

  void _onPlaybackChanged() {
    if (_disposed ||
        !_ownsPlayback ||
        !_turnComplete ||
        _audio.isPlaying.value) {
      return;
    }
    unawaited(stop());
  }

  void _fail(int request, Object error) {
    if (_disposed || request != _request) return;
    _error = AppLogger.redact(error.toString());
    AppLogger.log('VoicePreview', _error!, isError: true);
    unawaited(stop());
  }

  Future<void> stop() {
    if (_disposed) return Future<void>.value();
    _request++;
    _gemini?.dispose();
    _voiceId = null;
    _loading = false;
    notifyListeners();
    _operations = _operations.then((_) => _release());
    return _operations;
  }

  Future<void> _release() async {
    _timeout?.cancel();
    _timeout = null;
    _gemini?.dispose();
    _gemini = null;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    if (_ownsPlayback) {
      _ownsPlayback = false;
      await _audio.clearBuffer();
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _request++;
    _audio.isPlaying.removeListener(_onPlaybackChanged);
    // Teardown remains serialized with any pending audio initialization.
    _gemini?.dispose();
    unawaited(_operations.then((_) => _release()));
    super.dispose();
  }
}
