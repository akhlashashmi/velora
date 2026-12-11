import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velora/data/database.dart';
import 'package:velora/models/session_state.dart';
import 'package:velora/providers/history_provider.dart';
import 'package:velora/providers/session_provider.dart';
import 'package:velora/providers/settings_provider.dart';
import 'package:velora/services/assistant_service.dart';
import 'package:velora/services/audio_service.dart';
import 'package:velora/services/gemini_live_service.dart' show GeminiLiveService;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('assistant reopens live chats and starts new chats after they end', () async {
    SharedPreferences.setMockInitialValues({});
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final connections = StreamIterator(
      server.asyncMap(WebSocketTransformer.upgrade),
    );
    addTearDown(connections.cancel);
    final uri = Uri.parse('ws://127.0.0.1:${server.port}');

    final database = AppDatabase.forTesting(NativeDatabase.memory());
    final audio = _FakeAudioService();
    var fgsStartCount = 0;
    var fgsStopCount = 0;

    final container = ProviderContainer(
      overrides: [
        apiKeyProvider.overrideWithValue('local-test-key'),
        audioServiceProvider.overrideWithValue(audio),
        databaseProvider.overrideWithValue(database),
        geminiLiveSocketConnectorProvider.overrideWithValue(
          (_) => GeminiLiveService.openSocket(uri),
        ),
        assistantStatusReaderProvider.overrideWithValue(
          () async => const AssistantStatus(
            supported: true,
            isDefaultAssistant: true,
            microphoneGranted: true,
            notificationsEnabled: true,
            roleSupported: true,
          ),
        ),
        assistantForegroundStarterProvider.overrideWithValue(({
          required invocationId,
          required personaName,
          required voiceName,
          required muted,
        }) async {
          fgsStartCount++;
          return true;
        }),
        assistantForegroundStopperProvider.overrideWithValue(() async {
          expect(audio.recording, isFalse);
          fgsStopCount++;
        }),
      ],
    );
    addTearDown(database.close);
    addTearDown(audio.dispose);
    addTearDown(container.dispose);

    final notifier = container.read(sessionProvider.notifier);
    await container.read(settingsProvider.notifier).ready;

    final startFuture = notifier.startFreshAssistantChat('inv-1');
    expect(
      await connections.moveNext().timeout(const Duration(seconds: 5)),
      isTrue,
    );
    final peer = _FakePeer(connections.current);
    addTearDown(peer.close);
    await peer.acceptSetup();
    await startFuture;

    expect(fgsStartCount, 1);
    expect(audio.recording, isTrue);
    expect(
      container.read(sessionProvider).callState,
      LiveCallState.listening,
    );
    // Assistant-originated chat must NOT send the introductory greeting prompt.
    expect(peer.sentTexts, isEmpty);

    // Stale invocation IDs must be ignored.
    notifier.toggleMuteFromAssistant('stale-id');
    expect(container.read(sessionProvider).muted, isFalse);

    notifier.toggleMuteFromAssistant('inv-1');
    expect(container.read(sessionProvider).muted, isTrue);

    await notifier.startFreshAssistantChat('inv-while-listening');
    expect(fgsStartCount, 1);
    expect(
      container.read(sessionProvider).callState,
      LiveCallState.listening,
    );
    expect(container.read(sessionProvider).muted, isTrue);
    notifier.toggleMuteFromAssistant('inv-1');
    expect(container.read(sessionProvider).muted, isFalse);

    await notifier.endAssistantSession('stale-id');
    expect(container.read(sessionProvider).isSessionActive, isTrue);

    // Losing default-assistant role cleans up the active session.
    await notifier.handleAssistantRoleChanged(false);
    expect(container.read(sessionProvider).isSessionActive, isFalse);
    expect(fgsStopCount, greaterThanOrEqualTo(1));

    final restart = notifier.startFreshAssistantChat('inv-after-end');
    expect(
      await connections.moveNext().timeout(const Duration(seconds: 5)),
      isTrue,
    );
    final restartedPeer = _FakePeer(connections.current);
    addTearDown(restartedPeer.close);
    await restartedPeer.acceptSetup();
    await restart;
    expect(fgsStartCount, 2);
    expect(audio.recording, isTrue);
    expect(
      container.read(sessionProvider).callState,
      LiveCallState.listening,
    );
    await notifier.endAssistantSession('inv-after-end');
    expect(audio.recording, isFalse);
    expect(fgsStopCount, 2);
  });

  test('missing prerequisites block capture with actionable error', () async {
    SharedPreferences.setMockInitialValues({});
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    final audio = _FakeAudioService();
    var fgsStartCount = 0;

    final container = ProviderContainer(
      overrides: [
        apiKeyProvider.overrideWithValue(''),
        audioServiceProvider.overrideWithValue(audio),
        databaseProvider.overrideWithValue(database),
        assistantStatusReaderProvider.overrideWithValue(
          () async => const AssistantStatus(
            supported: true,
            isDefaultAssistant: true,
            microphoneGranted: false,
            notificationsEnabled: false,
            roleSupported: true,
          ),
        ),
        assistantForegroundStarterProvider.overrideWithValue(({
          required invocationId,
          required personaName,
          required voiceName,
          required muted,
        }) async {
          fgsStartCount++;
          return true;
        }),
      ],
    );
    addTearDown(database.close);
    addTearDown(audio.dispose);
    addTearDown(container.dispose);

    final notifier = container.read(sessionProvider.notifier);
    await notifier.startFreshAssistantChat('inv-missing-key');

    final state = container.read(sessionProvider);
    expect(state.callState, LiveCallState.error);
    expect(state.error, contains('API key'));
    expect(fgsStartCount, 0);
  });

  test('deleted selected persona falls back visibly to Companion', () async {
    SharedPreferences.setMockInitialValues({
      'selected_persona_id': 'deleted_persona_id',
    });
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final connections = StreamIterator(
      server.asyncMap(WebSocketTransformer.upgrade),
    );
    addTearDown(connections.cancel);
    final uri = Uri.parse('ws://127.0.0.1:${server.port}');

    final database = AppDatabase.forTesting(NativeDatabase.memory());
    final audio = _FakeAudioService();
    String? startedPersonaName;

    final container = ProviderContainer(
      overrides: [
        apiKeyProvider.overrideWithValue('local-test-key'),
        audioServiceProvider.overrideWithValue(audio),
        databaseProvider.overrideWithValue(database),
        geminiLiveSocketConnectorProvider.overrideWithValue(
          (_) => GeminiLiveService.openSocket(uri),
        ),
        assistantStatusReaderProvider.overrideWithValue(
          () async => const AssistantStatus(
            supported: true,
            isDefaultAssistant: true,
            microphoneGranted: true,
            notificationsEnabled: true,
            roleSupported: true,
          ),
        ),
        assistantForegroundStarterProvider.overrideWithValue(({
          required invocationId,
          required personaName,
          required voiceName,
          required muted,
        }) async {
          startedPersonaName = personaName;
          return true;
        }),
        assistantForegroundStopperProvider.overrideWithValue(() async {}),
      ],
    );
    addTearDown(database.close);
    addTearDown(audio.dispose);
    addTearDown(container.dispose);

    final notifier = container.read(sessionProvider.notifier);
    final startFuture = notifier.startFreshAssistantChat('inv-fallback');
    expect(
      await connections.moveNext().timeout(const Duration(seconds: 5)),
      isTrue,
    );
    final peer = _FakePeer(connections.current);
    addTearDown(peer.close);
    await peer.acceptSetup();
    await startFuture;

    expect(startedPersonaName, 'Personal Assistant');
    expect(container.read(settingsProvider).selectedPersonaId, 'assistant');
    await notifier.endAssistantSession('inv-fallback');
  });
}

class _FakeAudioService extends AudioService {
  bool _muted = false;
  bool recording = false;

  @override
  bool get isAudioSupported => true;

  @override
  bool get isMuted => _muted;

  @override
  Future<void> initAudio() async {}

  @override
  Future<void> startRecording(
    void Function(Uint8List chunk) onChunk, {
    void Function()? onBargeIn,
    void Function()? onGateClosed,
  }) async {
    recording = true;
  }

  @override
  Future<void> stopRecording() async {
    recording = false;
  }

  @override
  Future<void> clearBuffer({bool fromBargeIn = false}) async {}

  @override
  void toggleMute() {
    _muted = !_muted;
  }
}

class _FakePeer {
  _FakePeer(this._socket) {
    _sub = _socket.listen((raw) {
      final map = jsonDecode(raw as String) as Map<String, dynamic>;
      if (map.containsKey('setup')) {
        _setupCompleter.complete();
      } else if (map.containsKey('clientContent')) {
        sentTexts.add(raw);
      }
    });
  }

  final WebSocket _socket;
  final Completer<void> _setupCompleter = Completer<void>();
  final List<String> sentTexts = [];
  late final StreamSubscription<dynamic> _sub;

  Future<void> acceptSetup() async {
    await _setupCompleter.future.timeout(const Duration(seconds: 5));
    _socket.add(jsonEncode({'setupComplete': {}}));
  }

  Future<void> close() async {
    await _sub.cancel();
    await _socket.close();
  }
}
