import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velora/data/database.dart';
import 'package:velora/models/session_state.dart';
import 'package:velora/models/persona.dart';
import 'package:velora/providers/history_provider.dart';
import 'package:velora/providers/session_provider.dart';
import 'package:velora/providers/settings_provider.dart';
import 'package:velora/services/audio_service.dart';
import 'package:velora/services/gemini_live_service.dart'
    show GeminiLiveService;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('restores visible conversation before sending new call input', () async {
    SharedPreferences.setMockInitialValues({});
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final connections = StreamIterator(
      server.asyncMap(WebSocketTransformer.upgrade),
    );
    addTearDown(connections.cancel);
    final uri = Uri.parse('ws://127.0.0.1:${server.port}');

    const permissions = MethodChannel(
      'flutter.baseflow.com/permissions/methods',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(permissions, (_) async {
      return {Permission.microphone.value: PermissionStatus.granted.index};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(permissions, null));

    final database = AppDatabase.forTesting(NativeDatabase.memory());
    final audio = _TestAudio();
    final container = ProviderContainer(
      overrides: [
        apiKeyProvider.overrideWithValue('local-test-key'),
        audioServiceProvider.overrideWithValue(audio),
        databaseProvider.overrideWithValue(database),
        geminiLiveSocketConnectorProvider.overrideWithValue(
          (_) => GeminiLiveService.openSocket(uri),
        ),
      ],
    );
    addTearDown(database.close);
    addTearDown(audio.dispose);
    addTearDown(container.dispose);
    final notifier = container.read(sessionProvider.notifier);
    final repository = container.read(conversationRepositoryProvider);
    final settings = container.read(settingsProvider.notifier);
    await settings.ready;
    const guide = Persona(
      id: 'custom_travel_guide',
      name: 'Travel Guide',
      description: 'Helps plan trips.',
      systemPrompt: 'Remember to suggest scenic routes and mountain walks.',
      defaultVoiceId: 'aoede',
    );
    await settings.saveOrUpdatePersona(guide);

    Future<_LivePeer> nextConnection() async {
      expect(
        await connections.moveNext().timeout(const Duration(seconds: 5)),
        isTrue,
      );
      final peer = _LivePeer(connections.current);
      addTearDown(peer.close);
      return peer;
    }

    Future<SessionState> waitForTranscript(int length) async {
      final result = Completer<SessionState>();
      final subscription = container.listen(sessionProvider, (_, state) {
        if (state.transcripts.length == length && !result.isCompleted) {
          result.complete(state);
        }
      }, fireImmediately: true);
      try {
        return await result.future.timeout(const Duration(seconds: 5));
      } finally {
        subscription.close();
      }
    }

    final firstStart = notifier.startCall();
    final first = await nextConnection();
    expect(
      (await first.nextMessage())['setup'],
      isNot(contains('historyConfig')),
    );
    first.completeSetup();
    await firstStart;
    final greeting = await first.nextMessage();
    expect(greeting['realtimeInput']['text'], contains('introduce yourself'));
    expect((await first.nextMessage())['realtimeInput'], contains('audio'));

    first.send({
      'serverContent': {
        'inputTranscription': {'text': 'I am planning a trip to Hunza.'},
        'outputTranscription': {
          'text': 'Spring is a good time to visit Hunza.',
        },
        'turnComplete': true,
      },
    });
    final original = (await waitForTranscript(2)).transcripts;
    await notifier.endCall();
    expect(container.read(sessionProvider).transcripts, original);
    final firstSaved = (await repository.watchConversations().first).single;
    final chatId = firstSaved.id;
    final chatStartedAt = firstSaved.startedAt;

    await notifier.resetCall();
    expect(container.read(sessionProvider).transcripts, isEmpty);
    await settings.deleteCustomPersona(guide.id);
    expect(await notifier.openConversation(chatId), isTrue);
    expect(container.read(selectedPersonaProvider).toJson(), guide.toJson());
    expect(container.read(settingsProvider).customPersonas, isEmpty);
    expect(container.read(settingsProvider).selectedVoiceId, 'aoede');
    expect(
      container.read(sessionProvider).callState,
      LiveCallState.disconnected,
    );
    expect(
      container.read(sessionProvider).transcripts.map((entry) => entry.text),
      original.map((entry) => entry.text),
    );

    final secondStart = notifier.startCall();
    final second = await nextConnection();
    final setup = await second.nextMessage();
    expect(
      jsonEncode(setup['setup']['systemInstruction']),
      contains(guide.systemPrompt),
    );
    expect(setup['setup']['historyConfig'], {
      'initialHistoryInClientContent': true,
    });
    notifier.sendText('What did you say about the best time to go?');
    second.completeSetup();
    await secondStart;
    expect(await repository.countConversations(), 1);
    expect((await repository.conversationById(chatId))!.endedAt, isNull);
    expect(container.read(sessionProvider).startedAt, chatStartedAt);

    expect(await second.nextMessage(), {
      'clientContent': {
        'turns': [
          {
            'role': 'user',
            'parts': [
              {'text': 'I am planning a trip to Hunza.'},
            ],
          },
          {
            'role': 'model',
            'parts': [
              {'text': 'Spring is a good time to visit Hunza.'},
            ],
          },
        ],
        'turnComplete': true,
      },
    });
    expect((await second.nextMessage())['realtimeInput'], contains('audio'));
    expect(await second.nextMessage(), {
      'realtimeInput': {'text': 'What did you say about the best time to go?'},
    });
    expect(
      container
          .read(sessionProvider)
          .transcripts
          .take(2)
          .map((entry) => entry.text),
      original.map((entry) => entry.text),
    );
    expect(container.read(sessionProvider).transcripts.length, 3);
    second.send({
      'serverContent': {
        'outputTranscription': {'text': 'Spring is best'},
      },
    });
    await waitForTranscript(4);
    final completeReply = Completer<void>();
    final listener = container.listen(sessionProvider, (_, state) {
      if (state.transcripts.last.text.endsWith(' for that trip.') &&
          !completeReply.isCompleted) {
        completeReply.complete();
      }
    });
    second.send({
      'serverContent': {
        'outputTranscription': {'text': ' for that trip.'},
        'turnComplete': true,
      },
    });
    await completeReply.future.timeout(const Duration(seconds: 5));
    listener.close();
    await notifier.endCall();

    final saved = (await repository.watchConversations().first).single;
    expect(saved.id, chatId);
    expect(saved.turnCount, 4);
    expect(saved.startedAt, firstSaved.startedAt);
    expect(saved.conversation.endedAt, isNotNull);
    final turns = await repository.messagesFor(chatId);
    expect(turns.map((turn) => turn.sequence), [0, 1, 2, 3]);
    expect(
      turns.map((turn) => turn.content),
      container.read(sessionProvider).transcripts.map((entry) => entry.text),
    );

    final quietStart = notifier.startCall();
    final quiet = await nextConnection();
    expect((await quiet.nextMessage())['setup']['historyConfig'], {
      'initialHistoryInClientContent': true,
    });
    quiet.completeSetup();
    await quietStart;
    expect((await quiet.nextMessage())['clientContent']['turns'], hasLength(4));
    expect((await quiet.nextMessage())['realtimeInput'], contains('audio'));
    await notifier.endCall();
    final afterQuietCall = (await repository.watchConversations().first).single;
    expect(afterQuietCall.id, chatId);
    expect(afterQuietCall.turnCount, 4);

    await notifier.clearChat();
    final freshStart = notifier.startCall();
    final fresh = await nextConnection();
    expect(
      (await fresh.nextMessage())['setup'],
      isNot(contains('historyConfig')),
    );
    fresh.completeSetup();
    await freshStart;
    expect(
      (await fresh.nextMessage())['realtimeInput']['text'],
      contains('introduce yourself'),
    );
    fresh.send({
      'serverContent': {
        'inputTranscription': {'text': 'This is a new discussion.'},
        'turnComplete': true,
      },
    });
    await waitForTranscript(1);
    await notifier.endCall();
    final allSaved = await repository.watchConversations().first;
    expect(allSaved.length, 2);
    final freshSaved = allSaved.singleWhere((entry) => entry.id != chatId);
    expect(freshSaved.turnCount, 1);
    expect((await repository.conversationById(chatId))!.turnCount, 4);
  });
}

class _LivePeer {
  _LivePeer(this.socket) : messages = StreamIterator(socket);

  final WebSocket socket;
  final StreamIterator<dynamic> messages;

  void send(Map<String, dynamic> message) => socket.add(jsonEncode(message));

  void completeSetup() => send({'setupComplete': {}});

  Future<Map<String, dynamic>> nextMessage() async {
    expect(
      await messages.moveNext().timeout(const Duration(seconds: 5)),
      isTrue,
    );
    return jsonDecode(messages.current as String) as Map<String, dynamic>;
  }

  Future<void> close() async {
    await messages.cancel();
    await socket.close();
  }
}

class _TestAudio extends AudioService {
  @override
  Future<void> initAudio() async {}

  @override
  Future<void> startRecording(
    void Function(Uint8List chunk) onAudioChunk, {
    VoidCallback? onGateClosed,
  }) async {
    onAudioChunk(Uint8List(2));
  }
}
