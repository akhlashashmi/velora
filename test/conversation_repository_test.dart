import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/data/conversation_repository.dart';
import 'package:velora/data/database.dart';
import 'package:velora/models/session_state.dart';

void main() {
  late AppDatabase db;
  late ConversationRepository repo;

  final baseTime = DateTime(2026, 9, 24, 10, 0);

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = ConversationRepository(db);
  });

  tearDown(() => db.close());

  Future<int> newConversation({
    DateTime? startedAt,
    String personaName = 'Companion',
    String personaId = 'companion',
    String voiceName = 'Puck',
    String voiceId = 'puck',
  }) {
    return repo.startConversation(
      startedAt: startedAt ?? baseTime,
      personaId: personaId,
      personaName: personaName,
      voiceId: voiceId,
      voiceName: voiceName,
      language: 'English (US)',
    );
  }

  group('ConversationRepository', () {
    test(
      'version 1 history migrates without losing conversations or turns',
      () async {
        final legacy = AppDatabase.forTesting(
          NativeDatabase.memory(
            setup: (sqlite) {
              sqlite.execute('''
          CREATE TABLE conversations (
            id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
            started_at INTEGER NOT NULL, ended_at INTEGER,
            duration_seconds INTEGER NOT NULL DEFAULT 0,
            persona_id TEXT NOT NULL DEFAULT 'companion',
            persona_name TEXT NOT NULL DEFAULT 'Companion',
            voice_id TEXT NOT NULL DEFAULT 'puck', voice_name TEXT NOT NULL DEFAULT 'Puck',
            language TEXT NOT NULL DEFAULT 'English (US)',
            turn_count INTEGER NOT NULL DEFAULT 0, preview TEXT NOT NULL DEFAULT ''
          );
          CREATE TABLE conversation_messages (
            id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
            conversation_id INTEGER NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
            sequence INTEGER NOT NULL, speaker INTEGER NOT NULL,
            content TEXT NOT NULL, timestamp INTEGER NOT NULL
          );
          INSERT INTO conversations (id, started_at, turn_count, preview) VALUES (7, 1795900000, 1, 'Keep this chat');
          INSERT INTO conversation_messages (conversation_id, sequence, speaker, content, timestamp)
            VALUES (7, 0, 0, 'Keep this chat', 1795900000);
          PRAGMA user_version = 1;
        ''');
            },
          ),
        );
        try {
          final migrated = ConversationRepository(legacy);
          final row = (await migrated.conversationById(7))!;
          expect(row.personaSnapshot, isNull);
          expect(row.personaId, 'companion');
          expect(row.turnCount, 1);
          expect(
            (await migrated.messagesFor(7)).single.content,
            'Keep this chat',
          );
          final version = await legacy
              .customSelect('PRAGMA user_version')
              .getSingle();
          expect(version.read<int>('user_version'), 3);
          final remindersTable = await legacy
              .customSelect(
                "SELECT name FROM sqlite_master WHERE type='table' AND name='reminders'",
              )
              .getSingleOrNull();
          expect(remindersTable, isNotNull);
          await migrated.deleteConversation(7);
          expect(await migrated.messagesFor(7), isEmpty);
        } finally {
          await legacy.close();
        }
      },
    );

    test('startConversation stores the call metadata', () async {
      final id = await newConversation(
        personaId: 'psychologist',
        personaName: 'Psychologist',
        voiceId: 'charon',
        voiceName: 'Charon',
      );

      final row = await repo.conversationById(id);

      expect(row, isNotNull);
      expect(row!.personaName, 'Psychologist');
      expect(row.voiceName, 'Charon');
      expect(row.language, 'English (US)');
      expect(row.startedAt, baseTime);
      expect(row.endedAt, isNull);
      expect(row.turnCount, 0);
    });

    test(
      'appendMessage stores turns in order and tracks the turn count',
      () async {
        final id = await newConversation();

        await repo.appendMessage(
          conversationId: id,
          speaker: Speaker.assistant,
          content: 'Hello! How can I help?',
          timestamp: baseTime,
          sequence: 0,
        );
        await repo.appendMessage(
          conversationId: id,
          speaker: Speaker.user,
          content: 'Why is the sky blue?',
          timestamp: baseTime.add(const Duration(seconds: 3)),
          sequence: 1,
        );

        final messages = await repo.messagesFor(id);

        expect(messages.length, 2);
        expect(messages.first.speaker, Speaker.assistant);
        expect(messages.first.content, 'Hello! How can I help?');
        expect(messages.last.speaker, Speaker.user);
        expect(messages.last.content, 'Why is the sky blue?');

        final row = await repo.conversationById(id);
        expect(row!.turnCount, 2);
        expect(await repo.countMessages(id), 2);
      },
    );

    test('preview prefers the assistant opening line', () async {
      final id = await newConversation();

      await repo.appendMessage(
        conversationId: id,
        speaker: Speaker.user,
        content: 'Hello there',
        timestamp: baseTime,
        sequence: 0,
      );
      await repo.appendMessage(
        conversationId: id,
        speaker: Speaker.assistant,
        content: 'Hi! I am delighted to talk with you today about anything.',
        timestamp: baseTime.add(const Duration(seconds: 1)),
        sequence: 1,
      );

      final row = await repo.conversationById(id);

      expect(row!.preview, startsWith('Hi! I am delighted'));
    });

    test('updateMessageContent rewrites a streaming turn in place', () async {
      final id = await newConversation();

      final messageId = await repo.appendMessage(
        conversationId: id,
        speaker: Speaker.user,
        content: 'Why is the',
        timestamp: baseTime,
        sequence: 0,
      );
      await repo.updateMessageContent(
        messageId: messageId,
        content: 'Why is the sky blue?',
      );

      final messages = await repo.messagesFor(id);

      expect(messages.length, 1);
      expect(messages.single.content, 'Why is the sky blue?');
    });

    test('finishConversation records duration and turn count', () async {
      final id = await newConversation();
      await repo.appendMessage(
        conversationId: id,
        speaker: Speaker.assistant,
        content: 'Hello!',
        timestamp: baseTime,
        sequence: 0,
      );

      final endedAt = baseTime.add(const Duration(minutes: 2, seconds: 30));
      await repo.finishConversation(conversationId: id, endedAt: endedAt);

      final row = await repo.conversationById(id);

      expect(row!.endedAt, endedAt);
      expect(row.durationSeconds, 150);
      expect(row.turnCount, 1);
    });

    test('finishConversation ignores an unknown conversation', () async {
      await repo.finishConversation(conversationId: 999, endedAt: baseTime);

      expect(await repo.countConversations(), 0);
    });

    test('resumed calls accumulate active duration in the same chat', () async {
      final id = await newConversation();
      await repo.finishConversation(
        conversationId: id,
        endedAt: baseTime.add(const Duration(minutes: 2)),
        callDuration: const Duration(minutes: 2),
      );

      expect(await repo.resumeConversation(id), isTrue);
      final resumed = await repo.conversationById(id);
      expect(resumed!.endedAt, isNull);
      expect(resumed.startedAt, baseTime);
      expect(resumed.durationSeconds, 120);

      await repo.finishConversation(
        conversationId: id,
        endedAt: baseTime.add(const Duration(hours: 1, minutes: 3)),
        callDuration: const Duration(minutes: 3),
      );
      final finished = await repo.conversationById(id);
      expect(finished!.durationSeconds, 300);
      expect(
        finished.endedAt,
        baseTime.add(const Duration(hours: 1, minutes: 3)),
      );
      expect(await repo.countConversations(), 1);
      expect(await repo.resumeConversation(999), isFalse);
    });

    test('watchConversations lists the newest conversation first', () async {
      await newConversation(startedAt: DateTime(2026, 9, 22, 9));
      await newConversation(startedAt: DateTime(2026, 9, 24, 9));
      await newConversation(startedAt: DateTime(2026, 9, 23, 9));

      final list = await repo.watchConversations().first;

      expect(list.length, 3);
      expect(list[0].startedAt, DateTime(2026, 9, 24, 9));
      expect(list[1].startedAt, DateTime(2026, 9, 23, 9));
      expect(list[2].startedAt, DateTime(2026, 9, 22, 9));
    });

    test(
      'watchConversations searches turn text and reports a snippet',
      () async {
        final matching = await newConversation(
          startedAt: DateTime(2026, 9, 24, 9),
          personaName: 'Primary School Teacher',
        );
        await repo.appendMessage(
          conversationId: matching,
          speaker: Speaker.user,
          content: 'Why does Saturn have rings around it?',
          timestamp: DateTime(2026, 9, 24, 9),
          sequence: 0,
        );

        final other = await newConversation(
          startedAt: DateTime(2026, 9, 23, 9),
        );
        await repo.appendMessage(
          conversationId: other,
          speaker: Speaker.user,
          content: 'Tell me about volcanoes instead.',
          timestamp: DateTime(2026, 9, 23, 9),
          sequence: 0,
        );

        final results = await repo.watchConversations(query: 'saturn').first;

        expect(results.length, 1);
        expect(results.single.id, matching);
        expect(results.single.matchSnippet, contains('Saturn'));
      },
    );

    test('search is case-insensitive and ignores blank queries', () async {
      final id = await newConversation();
      await repo.appendMessage(
        conversationId: id,
        speaker: Speaker.user,
        content: 'URDU mein baat karein please',
        timestamp: baseTime,
        sequence: 0,
      );

      expect((await repo.watchConversations(query: 'urdu').first).length, 1);
      expect((await repo.watchConversations(query: 'URDU').first).length, 1);
      expect((await repo.watchConversations(query: '   ').first).length, 1);
      expect(
        (await repo.watchConversations(query: 'french').first).isEmpty,
        isTrue,
      );
    });

    test('deleteConversation removes its turns too', () async {
      final id = await newConversation();
      await repo.appendMessage(
        conversationId: id,
        speaker: Speaker.assistant,
        content: 'Hello!',
        timestamp: baseTime,
        sequence: 0,
      );

      await repo.deleteConversation(id);

      expect(await repo.countConversations(), 0);
      expect(await repo.messagesFor(id), isEmpty);
    });

    test('deleteAllConversations clears the history', () async {
      final a = await newConversation(startedAt: DateTime(2026, 9, 22));
      final b = await newConversation(startedAt: DateTime(2026, 9, 23));
      await repo.appendMessage(
        conversationId: a,
        speaker: Speaker.user,
        content: 'First',
        timestamp: DateTime(2026, 9, 22),
        sequence: 0,
      );
      await repo.appendMessage(
        conversationId: b,
        speaker: Speaker.user,
        content: 'Second',
        timestamp: DateTime(2026, 9, 23),
        sequence: 0,
      );

      await repo.deleteAllConversations();

      expect(await repo.countConversations(), 0);
      expect(await repo.messagesFor(a), isEmpty);
      expect(await repo.messagesFor(b), isEmpty);
    });

    test('turns map back to transcript entries for export', () async {
      final id = await newConversation();
      await repo.appendMessage(
        conversationId: id,
        speaker: Speaker.user,
        content: 'Why does Saturn have rings?',
        timestamp: baseTime,
        sequence: 0,
      );

      final entries = toTranscriptEntries(await repo.messagesFor(id));

      expect(entries.length, 1);
      expect(entries.single.speaker, Speaker.user);
      expect(entries.single.text, 'Why does Saturn have rings?');
      expect(entries.single.timestamp, baseTime);
    });
  });
}
