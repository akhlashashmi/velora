import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/models/voice_profile.dart';
import 'package:velora/services/audio_service.dart';
import 'package:velora/services/gemini_live_service.dart';
import 'package:velora/services/voice_preview_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('catalog contains every published Gemini Live voice once', () {
    const published = {
      'Zephyr',
      'Puck',
      'Charon',
      'Kore',
      'Fenrir',
      'Leda',
      'Orus',
      'Aoede',
      'Callirrhoe',
      'Autonoe',
      'Enceladus',
      'Iapetus',
      'Umbriel',
      'Algieba',
      'Despina',
      'Erinome',
      'Algenib',
      'Rasalgethi',
      'Laomedeia',
      'Achernar',
      'Alnilam',
      'Schedar',
      'Gacrux',
      'Pulcherrima',
      'Achird',
      'Zubenelgenubi',
      'Vindemiatrix',
      'Sadachbia',
      'Sadaltager',
      'Sulafat',
      'Dipper',
      'Pegasus',
      'Orbit',
      'Orion',
      'Ursa',
      'Vega',
      'Capella',
      'Eclipse',
      'Flare',
      'Glow',
    };
    expect(
      VoiceProfile.all.map((voice) => voice.name),
      unorderedEquals(published),
    );
    expect(VoiceProfile.all.map((voice) => voice.id).toSet(), hasLength(40));
    expect(VoiceProfile.maleVoices, hasLength(20));
    expect(VoiceProfile.femaleVoices, hasLength(20));
    expect(VoiceProfile.getById('pulcherrima').gender, VoiceGender.female);
  });

  late HttpServer server;
  late StreamIterator<WebSocket> connections;
  late _PreviewAudio audio;
  late VoicePreviewService preview;
  final peers = <WebSocket>[];

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    connections = StreamIterator(server.asyncMap(WebSocketTransformer.upgrade));
    audio = _PreviewAudio();
    preview = VoicePreviewService(
      audio,
      connectSocket: (_) => GeminiLiveService.openSocket(
        Uri.parse('ws://127.0.0.1:${server.port}'),
      ),
    );
  });

  tearDown(() async {
    await preview.stop();
    preview.dispose();
    await audio.dispose();
    for (final peer in peers) {
      await peer.close();
    }
    peers.clear();
    await connections.cancel();
    await server.close(force: true);
  });

  Future<StreamIterator<dynamic>> nextPeer() async {
    expect(
      await connections.moveNext().timeout(const Duration(seconds: 5)),
      isTrue,
    );
    peers.add(connections.current);
    return StreamIterator(connections.current);
  }

  Future<Map<String, dynamic>> message(StreamIterator<dynamic> peer) async {
    expect(await peer.moveNext().timeout(const Duration(seconds: 5)), isTrue);
    return jsonDecode(peer.current as String) as Map<String, dynamic>;
  }

  Future<void> until(bool Function() condition) async {
    if (condition()) return;
    final done = Completer<void>();
    void onChanged() {
      if (condition() && !done.isCompleted) done.complete();
    }

    preview.addListener(onChanged);
    try {
      await done.future.timeout(const Duration(seconds: 5));
    } finally {
      preview.removeListener(onChanged);
    }
  }

  test(
    'preview uses chosen Live voice, plays PCM and waits for the audio tail',
    () async {
      await preview.play(
        voice: VoiceProfile.getById('kore'),
        apiKey: 'test-key',
        language: 'English (US)',
      );
      final peer = await nextPeer();
      final setup = (await message(peer))['setup'];
      expect(
        setup['generationConfig']['speechConfig']['voiceConfig']['prebuiltVoiceConfig'],
        {'voiceName': 'Kore'},
      );
      expect(setup, isNot(contains('inputAudioTranscription')));
      expect(preview.loading, isTrue);
      peers.last.add(jsonEncode({'setupComplete': {}}));
      expect(
        (await message(peer))['realtimeInput']['text'],
        contains('sample of my voice'),
      );

      peers.last.add(
        jsonEncode({
          'serverContent': {
            'modelTurn': {
              'parts': [
                {
                  'inlineData': {
                    'mimeType': 'audio/pcm;rate=24000',
                    'data': base64Encode([1, 0, 2, 0]),
                  },
                },
              ],
            },
            'turnComplete': true,
          },
        }),
      );
      await until(() => !preview.loading);
      expect(audio.chunks.single, [1, 0, 2, 0]);
      expect(audio.recordings, 0);
      expect(preview.voiceId, 'kore');
      audio.isPlaying.value = false;
      await until(() => preview.voiceId == null);
      await preview.stop();
      expect(preview.error, isNull);
      await peer.cancel();
    },
  );

  test(
    'rapid switches keep only the latest preview and stop cancels pending audio',
    () async {
      final first = preview.play(
        voice: VoiceProfile.getById('puck'),
        apiKey: 'test-key',
        language: 'English (US)',
      );
      final second = preview.play(
        voice: VoiceProfile.getById('aoede'),
        apiKey: 'test-key',
        language: 'Urdu',
      );
      await Future.wait([first, second]);
      final peer = await nextPeer();
      final setup = (await message(peer))['setup'];
      expect(
        setup['generationConfig']['speechConfig']['voiceConfig']['prebuiltVoiceConfig']['voiceName'],
        'Aoede',
      );
      peers.last.add(jsonEncode({'setupComplete': {}}));
      expect((await message(peer))['realtimeInput']['text'], contains('سلام'));
      await preview.stop();
      expect(preview.voiceId, isNull);
      expect(preview.loading, isFalse);
      expect(audio.chunks, isEmpty);
      expect(audio.recordings, 0);
      await peer.cancel();
    },
  );

  test('empty audio response shows an error and can be retried', () async {
    await preview.play(
      voice: VoiceProfile.getById('puck'),
      apiKey: 'test-key',
      language: 'English (US)',
    );
    final peer = await nextPeer();
    await message(peer);
    peers.last.add(jsonEncode({'setupComplete': {}}));
    await message(peer);
    peers.last.add(
      jsonEncode({
        'serverContent': {'turnComplete': true},
      }),
    );
    await until(() => preview.error != null);
    expect(preview.voiceId, isNull);
    expect(preview.error, contains('no audio'));

    await preview.play(
      voice: VoiceProfile.getById('charon'),
      apiKey: 'test-key',
      language: 'English (US)',
    );
    expect(preview.error, isNull);
    expect(preview.voiceId, 'charon');
    await preview.stop();
    await peer.cancel();
  });
}

class _PreviewAudio extends AudioService {
  final chunks = <Uint8List>[];
  int recordings = 0;

  @override
  Future<void> initAudio() async {}

  @override
  void playPcmChunk(Uint8List chunk) {
    chunks.add(chunk);
    isPlaying.value = true;
  }

  @override
  Future<void> clearBuffer({bool fromBargeIn = false}) async {
    isPlaying.value = false;
  }

  @override
  Future<void> startRecording(
    void Function(Uint8List) onAudioChunk, {
    VoidCallback? onBargeIn,
    VoidCallback? onGateClosed,
  }) async {
    recordings++;
  }
}
