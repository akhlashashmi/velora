import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_pcm_sound/flutter_pcm_sound.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:record/record.dart';

import 'package:velora/services/app_logger.dart';

final audioServiceProvider = Provider<AudioService>((ref) {
  final service = AudioService();
  ref.onDispose(() => unawaited(service.dispose()));
  return service;
});

/// Audio engine (mic capture + PCM playback + hardware AEC & software half-duplex echo gate).
class AudioService {
  static const int captureSampleRate = 16000; // Gemini input rate
  static const int playbackSampleRate = 24000; // Gemini output rate
  static const int _captureFrameBytes = 1280; // 40 ms of 16 kHz mono PCM16

  /// Extra time the mic stays closed after the last queued audio finished, so
  /// the room's echo tail is not picked up either.
  static const Duration _echoTail = Duration(milliseconds: 500);

  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _recordSub;
  final List<int> _captureBuffer = <int>[];

  bool _isMuted = false;
  bool _audioSupported = true;
  bool _playerReady = false;
  bool _disposed = false;
  bool _gateSignalled = false;

  /// false (default): half-duplex. The mic is closed while Gemini is speaking,
  /// so it can never hear itself through the speaker.
  /// true: the user can interrupt Gemini (use with headphones / good AEC).
  bool allowBargeIn = false;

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
  final List<Int16List> _heldWhileFlushing = <Int16List>[];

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
  }) async {
    await stopRecording();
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
        audioManagerMode: AudioManagerMode.modeInCommunication,
        speakerphone: true,
        manageBluetooth: true,
      ),
    );

    final Stream<Uint8List> stream = await recorder.startStream(config);
    _captureBuffer.clear();
    _gateSignalled = false;

    _recordSub = stream.listen(
      (Uint8List chunk) {
        if (chunk.isEmpty || _isMuted) return;

        // Half-duplex echo protection.
        if (isMicGated) {
          if (!_gateSignalled) {
            _gateSignalled = true;
            _captureBuffer.clear();
            onGateClosed?.call();
          }
          return;
        }
        _gateSignalled = false;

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
            onAudioChunk(frame);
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
  }

  void toggleMute() {
    _isMuted = !_isMuted;
    _captureBuffer.clear();
    AppLogger.log('AudioManager', 'Mute state: $_isMuted');
  }

  Future<void> stopRecording() async {
    await _recordSub?.cancel();
    _recordSub = null;
    _captureBuffer.clear();
    final recorder = _recorder;
    _recorder = null;
    if (recorder != null) {
      try {
        await recorder.stop();
        await recorder.dispose();
      } catch (_) {}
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

    _extendPlaybackClock(sampleCount);
    if (_flushing) {
      _heldWhileFlushing.add(pcm);
      return;
    }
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

  /// Drops everything queued for playback (barge-in / hang up).
  Future<void> clearBuffer() async {
    if (_disposed) return;
    AppLogger.log('AudioManager', 'Resetting PCM playback buffer.');
    _carryByte = null;
    _playbackEnd = _clock.elapsed;
    _playbackTimer?.cancel();
    if (isPlaying.value) isPlaying.value = false;
    audioLevel.value = 0.0;
    _decayTimer?.cancel();
    _decayTimer = null;

    if (!_audioSupported || !_playerReady || _flushing) return;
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
      final held = List<Int16List>.from(_heldWhileFlushing);
      _heldWhileFlushing.clear();
      for (final pcm in held) {
        _feed(pcm);
      }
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
