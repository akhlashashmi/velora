import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:velora/services/microphone_speech_gate.dart';

void main() {
  late MicrophoneSpeechGate gate;
  late List<Uint8List> sent;
  late int ends;

  void feed(Uint8List pcm, {bool assistantSpeaking = false}) => gate.addFrame(
    pcm,
    assistantSpeaking: assistantSpeaking,
    send: sent.add,
    onSpeechEnd: () => ends++,
  );

  setUp(() {
    gate = MicrophoneSpeechGate();
    sent = [];
    ends = 0;
  });

  test(
    'silence, a click, a low hum and loud broadband noise send no turns',
    () {
      final random = math.Random(19);
      final click = _frame((index) => index == 180 ? 30000 : 0);
      feed(click);
    expect(sent, isEmpty, reason: 'a transient cannot open the mic');
      for (var frame = 0; frame < 50; frame++) {
        feed(
          _frame((index) {
            return 3000 *
                math.sin(2 * math.pi * 60 * (frame * 640 + index) / 16000);
          }),
        );
      }
      expect(sent, isEmpty, reason: 'low hum cannot open the mic');
      for (var frame = 0; frame < 50; frame++) {
        feed(_frame((_) => random.nextInt(6001) - 3000));
      }
      feed(Uint8List(MicrophoneSpeechGate.frameBytes));

      expect(sent, isEmpty);
      expect(ends, 0);
    },
  );

  test('confirmed speech sends its lead-in and ends once after a pause', () {
    final leadIn = _frame((index) => index.isEven ? 40 : -40);
    final voice = _voice(1800);
    final quiet = _frame((index) => 55 * math.sin(index / 63));
    feed(leadIn);
    feed(voice);
    expect(sent, [leadIn, voice]);
    feed(voice);
    expect(sent, [leadIn, voice, voice]);

    for (var frame = 0; frame < 20; frame++) {
      feed(quiet);
    }
    expect(ends, 1);
    expect(sent[3], same(quiet));
    expect(sent.last, everyElement(0));
    final sentAtEnd = sent.length;

    for (var frame = 0; frame < 20; frame++) {
      feed(quiet);
    }
    expect(sent, hasLength(sentAtEnd));
    expect(ends, 1);

    feed(voice);
    feed(voice);
    expect(sent.length, greaterThan(sentAtEnd));
    expect(sent.last, same(voice));
  });

  test('playback rejects faint voice-like audio and allows clear barge-in', () {
    final faint = _voice(175);
    for (var frame = 0; frame < 5; frame++) {
      feed(faint, assistantSpeaking: true);
    }
    expect(sent, isEmpty);
    expect(ends, 0);

    final voice = _voice(1300);
    feed(voice, assistantSpeaking: true);
    feed(voice, assistantSpeaking: true);
    expect(sent, isEmpty);
    feed(voice, assistantSpeaking: true);
    expect(sent, [faint, faint, faint, faint, faint, voice, voice, voice]);
  });

  test('reset drops unconfirmed audio and close signals an open turn once', () {
    final consonant = _frame((index) => index.isEven ? 35 : -35);
    gate.reset();
    feed(consonant);
    expect(sent, isEmpty);
    final voice = _voice(1400);
    feed(voice);
    expect(sent, [consonant, voice]);

    gate.close(() => ends++);
    gate.close(() => ends++);
    expect(ends, 1);
  });

  test('soft speech with leading consonant frames preserves starting audio', () {
    final consonant = _frame((index) => index.isEven ? 35 : -35);
    final softVoice = _voice(95);
    for (var i = 0; i < 4; i++) {
      feed(consonant);
    }
    expect(sent, isEmpty);
    feed(softVoice);
    feed(softVoice);
    expect(sent, hasLength(6));
    expect(sent.take(4), everyElement(same(consonant)));
  });
}

Uint8List _frame(num Function(int index) sample) {
  final bytes = ByteData(MicrophoneSpeechGate.frameBytes);
  for (var index = 0; index < bytes.lengthInBytes ~/ 2; index++) {
    bytes.setInt16(index * 2, sample(index).round(), Endian.little);
  }
  return bytes.buffer.asUint8List();
}

Uint8List _voice(int amplitude) => _frame((index) {
  final phase = 2 * math.pi * 175 * index / 16000;
  return amplitude * (math.sin(phase) + 0.4 * math.sin(3 * phase));
});
