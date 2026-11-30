import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velora/data/conversation_repository.dart';
import 'package:velora/data/database.dart';
import 'package:velora/models/persona.dart';
import 'package:velora/models/session_state.dart';
import 'package:velora/providers/history_provider.dart';
import 'package:velora/providers/session_provider.dart';
import 'package:velora/providers/settings_provider.dart';
import 'package:velora/widgets/open_saved_conversation.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase database;
  late ProviderContainer container;
  late ConversationRepository repository;
  late SessionNotifier session;

  const original = Persona(
    id: 'custom_mentor',
    name: 'My mentor',
    description: 'A personal mentor.',
    systemPrompt: 'Ask one thoughtful question at a time.',
    defaultVoiceId: 'kore',
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    database = AppDatabase.forTesting(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(database)],
    );
    repository = container.read(conversationRepositoryProvider);
    session = container.read(sessionProvider.notifier);
    await container.read(settingsProvider.notifier).ready;
  });

  tearDown(() async {
    container.dispose();
    await database.close();
  });

  Future<int> save({
    Persona? snapshot = original,
    String voiceId = 'kore',
  }) async {
    final id = await repository.startConversation(
      startedAt: DateTime(2026, 11, 29),
      personaId: original.id,
      personaName: original.name,
      persona: snapshot,
      voiceId: voiceId,
      voiceName: 'Kore',
      language: 'Urdu',
    );
    await repository.appendMessage(
      conversationId: id,
      sequence: 0,
      speaker: Speaker.user,
      content: 'Remember our plan for tomorrow.',
      timestamp: DateTime(2026, 11, 29),
    );
    return id;
  }

  test(
    'deleted persona resumes from its saved definition without restoring the library entry',
    () async {
      final id = await save();
      expect(await session.openConversation(id), isTrue);
      expect(
        container.read(selectedPersonaProvider).toJson(),
        original.toJson(),
      );
      final settings = container.read(settingsProvider);
      expect(settings.selectedVoiceId, 'kore');
      expect(settings.language, 'Urdu');
      expect(settings.customPersonas, isEmpty);
      final state = container.read(sessionProvider);
      expect(state.transcripts.single.text, 'Remember our plan for tomorrow.');
      expect(state.conversationId, id);
      expect(state.callState, LiveCallState.disconnected);
      expect(state.notice, contains('saved version'));
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getString('selected_persona_id'), 'companion');
    },
  );

  test(
    'editing a persona later does not change the saved chat instructions',
    () async {
      final settings = container.read(settingsProvider.notifier);
      await settings.saveOrUpdatePersona(
        original.copyWith(systemPrompt: 'Use a new style.'),
      );
      final id = await save();
      await session.openConversation(id);
      expect(
        container.read(selectedPersonaProvider).systemPrompt,
        original.systemPrompt,
      );
      // Explicitly selecting a persona leaves the saved version.
      await settings.updateSelectedPersonaId('companion');
      expect(container.read(selectedPersonaProvider).id, 'companion');
    },
  );

  test(
    'missing legacy persona requires a choice and leaves the visible chat intact',
    () async {
      final current = await save();
      await session.openConversation(current);
      final before = container.read(sessionProvider);
      final legacy = await save(snapshot: null);
      await expectLater(
        session.openConversation(legacy),
        throwsA(isA<MissingConversationPersona>()),
      );
      expect(container.read(sessionProvider), same(before));
      expect(
        (await repository.conversationById(legacy))!.personaSnapshot,
        isNull,
      );

      await session.openConversation(legacy, replacementPersonaId: 'companion');
      expect(container.read(selectedPersonaProvider).id, 'companion');
      final stored = (await repository.conversationById(legacy))!;
      expect(stored.personaId, 'companion');
      expect(ConversationRepository.savedPersona(stored)!.id, 'companion');
      expect(await repository.countMessages(legacy), 1);
    },
  );

  test(
    'legacy chat with an available persona captures a snapshot on open',
    () async {
      await container
          .read(settingsProvider.notifier)
          .saveOrUpdatePersona(original);
      final id = await save(snapshot: null);
      await session.openConversation(id);
      final stored = (await repository.conversationById(id))!;
      expect(
        ConversationRepository.savedPersona(stored)!.toJson(),
        original.toJson(),
      );
    },
  );

  test(
    'deleted conversation does not replace the current chat or settings',
    () async {
      final current = await save();
      await session.openConversation(current);
      final before = container.read(sessionProvider);
      final settings = container.read(settingsProvider);
      await expectLater(
        session.openConversation(999),
        throwsA(isA<ConversationUnavailable>()),
      );
      expect(container.read(sessionProvider), same(before));
      expect(container.read(settingsProvider), same(settings));
    },
  );

  test(
    'corrupt snapshot never silently selects an unrelated persona',
    () async {
      final id = await save();
      await database.customStatement(
        'UPDATE conversations SET persona_snapshot = ? WHERE id = ?',
        ['{broken', id],
      );
      await expectLater(
        session.openConversation(id),
        throwsA(isA<MissingConversationPersona>()),
      );
      await database.customStatement(
        'UPDATE conversations SET persona_snapshot = ? WHERE id = ?',
        [jsonEncode(Persona.presets.first.toJson()), id],
      );
      await expectLater(
        session.openConversation(id),
        throwsA(isA<MissingConversationPersona>()),
      );
    },
  );

  test(
    'unsupported saved voice uses an available voice with an explanation',
    () async {
      final id = await save(voiceId: 'retired_voice');
      await session.openConversation(id);
      expect(container.read(settingsProvider).selectedVoiceId, 'puck');
      expect(container.read(sessionProvider).notice, contains('unavailable'));
    },
  );

  test(
    'rapid opens are serialized and starting a fresh chat clears selection',
    () async {
      final id = await save();
      expect(
        await Future.wait([
          session.openConversation(id),
          session.openConversation(id),
        ]),
        [true, false],
      );
      await session.clearChat();
      expect(container.read(sessionProvider).conversationId, isNull);
      expect(container.read(settingsProvider).conversationPersona, isNull);
      expect(container.read(selectedPersonaProvider).id, 'companion');
      expect(await repository.countMessages(id), 1);
    },
  );

  test('the opening guard also covers the persona choice dialog', () {
    final opening = container.read(openingSavedConversationProvider.notifier);
    expect(opening.begin(1), isTrue);
    expect(opening.begin(2), isFalse);
    opening.finish();
    expect(opening.begin(2), isTrue);
  });
}
