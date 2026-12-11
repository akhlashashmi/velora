import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

/// Filters microphone input in 40 ms frames of 16 kHz mono PCM16.
///
/// Uses a generous pre-roll ring buffer (560 ms) and consonant-aware onset
/// detection so the start of the user's speech is never clipped—especially
/// during barge-in while the assistant is still speaking.
class MicrophoneSpeechGate {
  static const frameBytes = 1280;

  /// 14 frames * 40 ms = 560 ms pre-roll ring buffer so soft consonants and
  /// word onsets before pitch lock are preserved in full.
  static const _leadInFrames = 14;

  /// 20 frames * 40 ms = 800 ms of quiet before closing the turn so natural
  /// mid-sentence breaths never prematurely cut off the user.
  static const _endAfterFrames = 20;

  /// 10 frames * 40 ms = 400 ms of raw audio tail after last voiced frame so
  /// trailing consonants and soft endings remain crisp.
  static const _rawTailFrames = 10;

  static const _minimumRms = 48.0;
  static const _bargeInMinimumRms = 240.0;
  static const _strongUnvoicedBargeInRms = 420.0;

  final _leadIn = Queue<({Uint8List pcm, bool voiced})>();
  final _silence = Uint8List(frameBytes);
  final _pitchSamples = Float64List(frameBytes ~/ 8);
  double _noiseRms = _minimumRms / 2;
  bool _open = false;
  int _quietFrames = 0;

  bool get isOpen => _open;

  void addFrame(
    Uint8List pcm, {
    required bool assistantSpeaking,
    required void Function(Uint8List) send,
    void Function()? onSpeechEnd,
    void Function()? onBargeIn,
  }) {
    final rms = _measureRms(pcm);
    final ratio = assistantSpeaking ? 4.2 : (_open ? 1.3 : 1.75);
    final floor = assistantSpeaking ? _bargeInMinimumRms : _minimumRms;
    final threshold = math.max(floor, _noiseRms * ratio);

    final hasPitch = rms >= threshold && _hasVoicePeriod(
      minCorrelation: assistantSpeaking ? 0.42 : 0.34,
    );
    // Catch strong unvoiced starts/plosives ("Stop!", "Set!", "Cancel!") that
    // have high energy before vocal-cord periodicity locks in.
    // Keep the unvoiced fast path for playback interruption, but rely on
    // voiced confirmation for normal capture so clicks and broadband noise
    // cannot open a user turn. Consonant lead-ins remain buffered until a
    // voiced frame confirms speech.
    final strongOnset = assistantSpeaking &&
        rms >= math.max(_strongUnvoicedBargeInRms, _noiseRms * 6.0);
    final voiced = hasPitch || strongOnset;

    if (_open) {
      _quietFrames = voiced ? 0 : _quietFrames + 1;
      if (_quietFrames >= _endAfterFrames) {
        close(onSpeechEnd);
        return;
      }
      // Keep consonants and short speech gaps. Silence replaces the longer
      // tail so steady room noise does not hold the turn open indefinitely.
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

    if (!voiced) return;

    if (assistantSpeaking) {
      // Require 3 consecutive voiced frames (120 ms) during playback so
      // speaker echo bursts never trigger false barge-in interruptions.
      var consecutiveVoiced = 0;
      for (final frame in _leadIn.toList().reversed) {
        if (frame.voiced) {
          consecutiveVoiced++;
        } else {
          break;
        }
      }
      if (consecutiveVoiced < 3) return;
    } else {
      final voicedCount = _leadIn.where((frame) => frame.voiced).length;
      final immediateOpen = rms >= threshold * 1.65;
      if (voicedCount < 2 && !immediateOpen) return;
    }

    _open = true;
    _quietFrames = 0;

    // Trigger immediate local playback cut-off on barge-in BEFORE flushing
    // pre-roll frames so the speaker stops at ~0 ms instead of waiting for
    // a server round-trip.
    if (assistantSpeaking) {
      onBargeIn?.call();
    }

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

  bool _hasVoicePeriod({double minCorrelation = 0.34}) {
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
      if (rising && previous >= minCorrelation && correlation <= previous) {
        return true;
      }
      rising = correlation > previous;
      previous = correlation;
    }
    return false;
  }
}
