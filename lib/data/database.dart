import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../models/session_state.dart';

part 'database.g.dart';

/// One saved chat, which can span multiple Gemini Live calls.
///
/// The persona/voice/language columns are denormalised on purpose: they
/// capture the first call's settings for the chat.
@DataClassName('Conversation')
class Conversations extends Table {
  IntColumn get id => integer().autoIncrement()();

  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get endedAt => dateTime().nullable()();
  IntColumn get durationSeconds => integer().withDefault(const Constant(0))();

  TextColumn get personaId => text().withDefault(const Constant('companion'))();
  TextColumn get personaName =>
      text().withDefault(const Constant('Companion'))();

  /// Full persona definition, retained even if the library entry is edited or
  /// deleted. Null for chats saved before schema version 2.
  TextColumn get personaSnapshot => text().nullable()();
  TextColumn get voiceId => text().withDefault(const Constant('puck'))();
  TextColumn get voiceName => text().withDefault(const Constant('Puck'))();
  TextColumn get language =>
      text().withDefault(const Constant('English (US)'))();

  /// Number of stored turns (see [ConversationMessages]).
  IntColumn get turnCount => integer().withDefault(const Constant(0))();

  /// Short excerpt of the conversation, shown in the history list.
  TextColumn get preview => text().withDefault(const Constant(''))();
}

/// A single turn (one speaker's message) inside a [Conversations] row.
@DataClassName('ConversationMessage')
class ConversationMessages extends Table {
  IntColumn get id => integer().autoIncrement()();

  IntColumn get conversationId =>
      integer().references(Conversations, #id, onDelete: KeyAction.cascade)();

  /// Position of this turn inside the conversation, starting at 0.
  ///
  /// Timestamps are stored at second resolution, so two turns can share a
  /// timestamp; this column keeps the ordering stable.
  IntColumn get sequence => integer()();

  IntColumn get speaker => intEnum<Speaker>()();

  /// Named `content` rather than `text` because a column called `text` would
  /// shadow the inherited [Table.text] builder method and silently recurse.
  TextColumn get content => text()();

  DateTimeColumn get timestamp => dateTime()();
}

enum ReminderStatus { scheduled, pendingPermission, completed }

enum ReminderRepeatRule { none, daily, weekly }

/// Persistent on-device reminder backed by Android's exact AlarmManager.
@DataClassName('Reminder')
class Reminders extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text()();
  TextColumn get notes => text().withDefault(const Constant(''))();
  DateTimeColumn get triggerAt => dateTime()();
  IntColumn get repeatRule =>
      intEnum<ReminderRepeatRule>().withDefault(const Constant(0))();
  IntColumn get status =>
      intEnum<ReminderStatus>().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get conversationId => integer().nullable()();
}

@DriftDatabase(tables: [Conversations, ConversationMessages, Reminders])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  /// Used by tests to run against an in-memory executor.
  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      onCreate: (Migrator m) async {
        await m.createAll();
      },
      onUpgrade: (m, from, to) async {
        if (from < 2) {
          await m.addColumn(conversations, conversations.personaSnapshot);
        }
        if (from < 3) {
          await m.createTable(reminders);
        }
      },
      beforeOpen: (details) async {
        // Required for the cascade delete on ConversationMessages.conversationId.
        await customStatement('PRAGMA foreign_keys = ON');
      },
    );
  }
}

QueryExecutor _openConnection() {
  return driftDatabase(name: 'velora_history');
}
