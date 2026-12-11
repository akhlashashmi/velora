import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_pcm_sound/flutter_pcm_sound.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:record/record.dart';

import 'app_logger.dart';
import 'microphone_speech_gate.dart';

final audioServiceProvider = Provider<AudioService>((ref) {
  final service = AudioService();
  ref.onDispose(() => unawaited(service.dispose()));
  return service;
});

/// Audio engine (mic capture + PCM playback + hardware AEC & software half-duplex echo gate).
class AudioService {
  static const int captureSampleRate = 16000; // Gemini input rate
  static const int playbackSampleRate = 24000; // Gemini output rate
  static const int _captureFrameBytes = MicrophoneSpeechGate.frameBytes;

  /// Extra time the mic stays closed after the last queued audio finished, so
  /// Extra time the mic stays closed after the last queued audio finished in half-duplex mode.
  static const Duration _echoTail = Duration(milliseconds: 300);

  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _recordSub;
  Future<void>? _captureOperation;
  final List<int> _captureBuffer = <int>[];
  final _speechGate = MicrophoneSpeechGate();

  bool _isMuted = false;
  bool _audioSupported = true;
  bool _playerReady = false;
  bool _disposed = false;

  /// true (default): full-duplex barge-in. The user can interrupt Gemini mid-talking by speaking.
  /// false: half-duplex. The mic is closed while Gemini is speaking (echo protection for legacy devices).
  bool allowBargeIn = true;

  // Playback clock. Gemini streams audio faster than real time, so we track
  // how long the queued audio will keep playing on the device.
  final Stopwatch _clock = Stopwatch()..start();
  Duration _playbackEnd = Duration.zero;
  Timer? _playbackTimer;
  final ValueNotifier<bool> isPlaying = ValueNotifier<bool>(false);

  /// Real-time audio energy / RMS amplitude (0.0 to 1.0).
  /// Responds quickly to both user speech input and Gemini speech output.
  final ValueNotifier<double> audioLevel = ValueNotifier<double>(0.0);
  Timer? _decayTimer;

  int? _carryByte; // keeps 16-bit samples aligned if a chunk has an odd length
  bool _flushing = false;
  Duration _suppressPlaybackUntil = Duration.zero;

  bool get isMuted => _isMuted;
  bool get isAudioSupported => _audioSupported;
  bool get isMicGated =>
      !allowBargeIn && _clock.elapsed < _playbackEnd + _echoTail;

  void _updateAudioLevel(double targetLevel) {
    if (_disposed) return;
    // Fast attack with responsive blend
    if (targetLevel > audioLevel.value) {
      audioLevel.value = (audioLevel.value * 0.25) + (targetLevel * 0.75);
    } else {
      audioLevel.value = (audioLevel.value * 0.70) + (targetLevel * 0.30);
    }
    _ensureDecayTimer();
  }

  void _ensureDecayTimer() {
    if (_decayTimer != null && _decayTimer!.isActive) return;
    _decayTimer = Timer.periodic(const Duration(milliseconds: 35), (timer) {
      if (_disposed) {
        timer.cancel();
        _decayTimer = null;
        return;
      }
      if (audioLevel.value > 0.008) {
        audioLevel.value = audioLevel.value * 0.84;
      } else {
        audioLevel.value = 0.0;
        timer.cancel();
        _decayTimer = null;
      }
    });
  }

  Future<void> initAudio() async {
    if (_playerReady) return;
    AppLogger.log('AudioManager', 'Configuring 24 kHz PCM playback...');
    try {
      await FlutterPcmSound.setup(
        sampleRate: playbackSampleRate,
        channelCount: 1,
      );
      FlutterPcmSound.start();
      _playerReady = true;
      _audioSupported = true;
      AppLogger.log('AudioManager', 'PCM playback ready.');
    } catch (e) {
      _audioSupported = false;
      AppLogger.log(
        'AudioManager',
        'PCM audio not supported on this platform: $e',
        isError: true,
      );
    }
  }

  // ---- capture --------------------------------------------------------------

  Future<void> startRecording(
    void Function(Uint8List chunk) onAudioChunk, {
    VoidCallback? onGateClosed,
    VoidCallback? onBargeIn,
  }) => _queueCaptureOperation(() async {
    await _stopRecording();
    if (_disposed) return;
    AppLogger.log(
      'AudioManager',
      'Starting 16 kHz mic capture (echo cancel + noise suppression)...',
    );

    final recorder = AudioRecorder();
    _recorder = recorder;

    final config = RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: captureSampleRate,
      numChannels: 1,
      autoGain: true,
      echoCancel: true,
      noiseSuppress: true,
      androidConfig: AndroidRecordConfig(
        audioSource: AndroidAudioSource.voiceCommunication,
        audioManagerMode: AudioManagerMode.modeNormal,
        speakerphone: true,
        manageBluetooth: true,
      ),
    );

    final Stream<Uint8List> stream = await recorder.startStream(config);

    _recordSub = stream.listen(
      (Uint8List chunk) {
        if (chunk.isEmpty || _isMuted) return;

        // Half-duplex echo protection.
        if (isMicGated) {
          _captureBuffer.clear();
          _speechGate.close(onGateClosed);
          return;
        }

        // Dynamic mic input amplitude calculation
        if (chunk.lengthInBytes >= 64) {
          double sumSquares = 0.0;
          final int samples = chunk.lengthInBytes ~/ 2;
          final ByteData bd = ByteData.sublistView(chunk);
          final int step = math.max(1, samples ~/ 48);
          int count = 0;
          for (int i = 0; i < samples; i += step) {
            final sample = bd.getInt16(i * 2, Endian.little);
            sumSquares += sample * sample;
            count++;
          }
          if (count > 0) {
            final double rms = math.sqrt(sumSquares / count);
            final double normalized = ((rms - 150) / 2400.0).clamp(0.0, 1.0);
            _updateAudioLevel(normalized);
          }
        }

        _captureBuffer.addAll(chunk);
        while (_captureBuffer.length >= _captureFrameBytes) {
          final frame = Uint8List.fromList(
            _captureBuffer.sublist(0, _captureFrameBytes),
          );
          _captureBuffer.removeRange(0, _captureFrameBytes);
          try {
            _speechGate.addFrame(
              frame,
              assistantSpeaking: isPlaying.value,
              send: onAudioChunk,
              onSpeechEnd: onGateClosed,
              onBargeIn: () {
                if (!allowBargeIn) return;
                unawaited(clearBuffer(fromBargeIn: true));
                onBargeIn?.call();
              },
            );
          } catch (e) {
            AppLogger.log(
              'AudioManager',
              'Error sending mic chunk: $e',
              isError: true,
            );
          }
        }
      },
      onError: (Object e) {
        AppLogger.log('AudioManager', 'Mic stream error: $e', isError: true);
      },
    );
  });

  void toggleMute() {
    _isMuted = !_isMuted;
    _captureBuffer.clear();
    _speechGate.reset();
    AppLogger.log('AudioManager', 'Mute state: $_isMuted');
  }

  Future<void> _queueCaptureOperation(Future<void> Function() operation) {
    final pending = _captureOperation;
    final next = pending == null
        ? operation()
        : pending.then((_) => operation(), onError: (Object _) => operation());
    _captureOperation = next;
    void clearOperation() {
      if (identical(_captureOperation, next)) _captureOperation = null;
    }
    unawaited(next.then((_) => clearOperation(), onError: (Object _) {
      clearOperation();
    }));
    return next;
  }

  Future<void> stopRecording() => _queueCaptureOperation(_stopRecording);

  Future<void> _stopRecording() async {
    final subscription = _recordSub;
    _recordSub = null;
    _captureBuffer.clear();
    _speechGate.reset();
    final recorder = _recorder;
    _recorder = null;
    try {
      await subscription?.cancel();
    } catch (error) {
      AppLogger.log('AudioManager', 'Could not cancel the mic stream: $error', isError: true);
    } finally {
      if (recorder != null) {
        try {
          await recorder.stop();
        } catch (_) {
          // The recorder may have failed during startup.
        } finally {
          try {
            await recorder.dispose();
          } catch (error) {
            AppLogger.log('AudioManager', 'Could not dispose the recorder: $error', isError: true);
          }
        }
      }
    }
  }

  // ---- playback -------------------------------------------------------------

  void playPcmChunk(Uint8List incoming) {
    if (_disposed || !_audioSupported || !_playerReady || incoming.isEmpty) {
      return;
    }

    Uint8List data = incoming;
    final int? carry = _carryByte;
    if (carry != null) {
      final merged = Uint8List(incoming.length + 1);
      merged[0] = carry;
      merged.setRange(1, merged.length, incoming);
      data = merged;
      _carryByte = null;
    }
    if (data.length.isOdd) {
      _carryByte = data[data.length - 1];
      data = Uint8List.sublistView(data, 0, data.length - 1);
    }
    if (data.isEmpty) return;

    final int sampleCount = data.lengthInBytes ~/ 2;
    final Int16List pcm;
    if (data.offsetInBytes % 2 == 0) {
      pcm = data.buffer.asInt16List(data.offsetInBytes, sampleCount);
    } else {
      final byteData = ByteData.sublistView(data);
      pcm = Int16List(sampleCount);
      for (int i = 0; i < sampleCount; i++) {
        pcm[i] = byteData.getInt16(i * 2, Endian.little);
      }
    }

    // Dynamic Gemini voice output amplitude calculation
    if (pcm.isNotEmpty) {
      double sumSquares = 0.0;
      final int step = math.max(1, pcm.length ~/ 48);
      int count = 0;
      for (int i = 0; i < pcm.length; i += step) {
        final sample = pcm[i];
        sumSquares += sample * sample;
        count++;
      }
      if (count > 0) {
        final double rms = math.sqrt(sumSquares / count);
        final double normalized = ((rms - 120) / 2800.0).clamp(0.0, 1.0);
        _updateAudioLevel(normalized);
      }
    }

    // If resetting buffer during an interruption or within the immediate local
    // barge-in tail window, drop trailing packets from the interrupted turn.
    if (_flushing || _clock.elapsed < _suppressPlaybackUntil) {
      return;
    }
    _extendPlaybackClock(sampleCount);
    _feed(pcm);
  }

  void _feed(Int16List pcm) {
    try {
      FlutterPcmSound.feed(PcmArrayInt16.fromList(pcm));
    } catch (e) {
      AppLogger.log('AudioManager', 'Error feeding PCM: $e', isError: true);
    }
  }

  void _extendPlaybackClock(int samples) {
    final Duration now = _clock.elapsed;
    final Duration chunk = Duration(
      microseconds: samples * 1000000 ~/ playbackSampleRate,
    );
    final Duration start = _playbackEnd > now ? _playbackEnd : now;
    _playbackEnd = start + chunk;
    if (!isPlaying.value) isPlaying.value = true;
    _armPlaybackTimer();
  }

  void _armPlaybackTimer() {
    _playbackTimer?.cancel();
    final Duration remaining = _playbackEnd - _clock.elapsed;
    _playbackTimer = Timer(
      remaining > Duration.zero ? remaining : Duration.zero,
      _onPlaybackTimer,
    );
  }

  void _onPlaybackTimer() {
    if (_disposed) return;
    if (_clock.elapsed >= _playbackEnd) {
      if (isPlaying.value) isPlaying.value = false;
    } else {
      _armPlaybackTimer();
    }
  }

  /// Drops everything queued for playback immediately (barge-in / hang up).
  Future<void> clearBuffer({bool fromBargeIn = false}) async {
    if (_disposed) return;
    final now = _clock.elapsed;
    final hadQueuedAudio = isPlaying.value || _playbackEnd > now;
    if (fromBargeIn) {
      // Drop any late in-flight packets from the interrupted turn for 280 ms.
      _suppressPlaybackUntil = now + const Duration(milliseconds: 280);
    } else {
      // Server confirmed interruption; allow the next fresh assistant turn.
      _suppressPlaybackUntil = Duration.zero;
    }
    _carryByte = null;
    _playbackEnd = now;
    _playbackTimer?.cancel();
    _playbackTimer = null;
    if (isPlaying.value) isPlaying.value = false;
    audioLevel.value = 0.0;
    _decayTimer?.cancel();
    _decayTimer = null;

    if (!hadQueuedAudio || !_audioSupported || !_playerReady || _flushing) {
      return;
    }
    AppLogger.log('AudioManager', 'Resetting PCM playback buffer for interruption.');
    _flushing = true;
    try {
      await FlutterPcmSound.setup(
        sampleRate: playbackSampleRate,
        channelCount: 1,
      );
      FlutterPcmSound.start();
    } catch (e) {
      AppLogger.log('AudioManager', 'Error resetting buffer: $e', isError: true);
    } finally {
      _flushing = false;
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    AppLogger.log('AudioManager', 'Disposing audio engine.');
    _playbackTimer?.cancel();
    _decayTimer?.cancel();
    _decayTimer = null;
    await stopRecording();
    if (_audioSupported && _playerReady) {
      try {
        await FlutterPcmSound.release();
      } catch (e) {
        AppLogger.log('AudioManager', 'Error releasing audio: $e', isError: true);
      }
    }
    _playerReady = false;
    isPlaying.dispose();
    audioLevel.dispose();
  }
}
