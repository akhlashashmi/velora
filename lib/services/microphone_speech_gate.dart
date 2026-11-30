import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

/// Filters microphone input in 40 ms frames of 16 kHz mono PCM16.
class MicrophoneSpeechGate {
  static const frameBytes = 1280;
  static const _leadInFrames = 6;
  static const _endAfterFrames = 12;
  static const _rawTailFrames = 6;
  static const _minimumRms = 55.0;
  static const _bargeInMinimumRms = 160.0;

  final _leadIn = Queue<({Uint8List pcm, bool voiced})>();
  final _silence = Uint8List(frameBytes);
  final _pitchSamples = Float64List(frameBytes ~/ 8);
  double _noiseRms = _minimumRms / 2;
  bool _open = false;
  int _quietFrames = 0;

  void addFrame(
    Uint8List pcm, {
    required bool assistantSpeaking,
    required void Function(Uint8List) send,
    void Function()? onSpeechEnd,
  }) {
    final rms = _measureRms(pcm);
    final ratio = assistantSpeaking ? 3.5 : (_open ? 1.35 : 1.85);
    final floor = assistantSpeaking ? _bargeInMinimumRms : _minimumRms;
    final threshold = math.max(floor, _noiseRms * ratio);
    final voiced = rms >= threshold && _hasVoicePeriod();

    if (_open) {
      _quietFrames = voiced ? 0 : _quietFrames + 1;
      if (_quietFrames >= _endAfterFrames) {
        close(onSpeechEnd);
        return;
      }
      // Keep consonants and short speech gaps. Silence replaces the longer
      // tail so the room noise can't be mistaken for the end of a sentence.
      send(_quietFrames <= _rawTailFrames ? pcm : _silence);
      return;
    }

    if (!voiced && !assistantSpeaking) {
      // Learn steady background levels without letting one loud click raise
      // the threshold for the next word.
      final background = math.min(rms, _noiseRms * 2);
      _noiseRms += (background - _noiseRms) * 0.08;
    }
    _leadIn.addLast((pcm: pcm, voiced: voiced));
    if (_leadIn.length > _leadInFrames) _leadIn.removeFirst();

    if (!voiced || _leadIn.where((frame) => frame.voiced).length < 2) return;
    _open = true;
    for (final frame in _leadIn) {
      send(frame.pcm);
    }
    _leadIn.clear();
  }

  /// Drops buffered candidates and closes a turn only if audio was forwarded.
  void close(void Function()? onSpeechEnd) {
    final wasOpen = _open;
    _open = false;
    _quietFrames = 0;
    _leadIn.clear();
    if (wasOpen) onSpeechEnd?.call();
  }

  void reset() {
    close(null);
    _noiseRms = _minimumRms / 2;
  }

  double _measureRms(Uint8List pcm) {
    final bytes = ByteData.sublistView(pcm);
    double sum = 0;
    double sumSquares = 0;
    for (var index = 0; index < _pitchSamples.length; index++) {
      final offset = index * 8;
      // Average four 16 kHz samples for the 4 kHz pitch analysis.
      final sample =
          (bytes.getInt16(offset, Endian.little) +
              bytes.getInt16(offset + 2, Endian.little) +
              bytes.getInt16(offset + 4, Endian.little) +
              bytes.getInt16(offset + 6, Endian.little)) /
          4;
      _pitchSamples[index] = sample;
      sum += sample;
      sumSquares += sample * sample;
    }
    final mean = sum / _pitchSamples.length;
    return math.sqrt(
      math.max(0, sumSquares / _pitchSamples.length - mean * mean),
    );
  }

  bool _hasVoicePeriod() {
    // Look for a local autocorrelation peak at a human pitch (80–500 Hz).
    // Broadband noise lacks this pattern and low mains hum peaks below it.
    var previous = 1.0;
    var rising = false;
    for (var lag = 7; lag <= 51; lag++) {
      double dot = 0;
      double leftEnergy = 0;
      double rightEnergy = 0;
      for (var index = lag + 1; index < _pitchSamples.length; index++) {
        // First differences remove DC and reduce the influence of low rumble.
        final left = _pitchSamples[index] - _pitchSamples[index - 1];
        final right =
            _pitchSamples[index - lag] - _pitchSamples[index - lag - 1];
        dot += left * right;
        leftEnergy += left * left;
        rightEnergy += right * right;
      }
      final energy = math.sqrt(leftEnergy * rightEnergy);
      final correlation = energy == 0 ? 0.0 : dot / energy;
      if (rising && previous >= 0.38 && correlation <= previous) return true;
      rising = correlation > previous;
      previous = correlation;
    }
    return false;
  }
}
