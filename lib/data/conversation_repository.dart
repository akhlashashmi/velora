import 'dart:convert';

import 'package:drift/drift.dart';

import '../models/persona.dart';
import '../models/session_state.dart';
import 'database.dart';

const String _kActionsEnvelopePrefix = '\u001EVELORA_ACTIONS_V1:';

/// Encodes a turn's spoken text and optional tool-calling records into the
/// existing `ConversationMessages.content` column with zero DB schema migration.
/// Plain turns without tool actions are stored verbatim as plain text.
String encodeStoredMessageContent(
  String text, [
  List<AgentActionRecord> actions = const [],
]) {
  if (actions.isEmpty) return text;
  final serialized = jsonEncode([for (final a in actions) a.toJson()]);
  return '$text$_kActionsEnvelopePrefix$serialized';
}

/// Decodes a stored `ConversationMessages.content` string back into clean text
/// and its chronological list of [AgentActionRecord] entries.
({String text, List<AgentActionRecord> actions}) decodeStoredMessageContent(
  String raw,
) {
  final markerIdx = raw.lastIndexOf(_kActionsEnvelopePrefix);
  if (markerIdx < 0) {
    return (text: raw, actions: const <AgentActionRecord>[]);
  }
  final textPart = raw.substring(0, markerIdx);
  final jsonPart = raw.substring(markerIdx + _kActionsEnvelopePrefix.length);
  try {
    final decoded = jsonDecode(jsonPart);
    if (decoded is List) {
      final parsed = <AgentActionRecord>[
        for (final item in decoded)
          if (item is Map)
            AgentActionRecord.fromJson(Map<String, dynamic>.from(item)),
      ];
      return (text: textPart, actions: parsed);
    }
  } catch (_) {
    // Fall back safely if legacy/corrupted payload is encountered.
  }
  return (text: textPart, actions: const <AgentActionRecord>[]);
}

/// A saved conversation plus, while searching, the first turn that matched.
class ConversationSummary {
  final Conversation conversation;

  /// Excerpt around the matched text; null when the list is not filtered.
  final String? matchSnippet;

  const ConversationSummary({required this.conversation, this.matchSnippet});

  int get id => conversation.id;
  String get personaName => conversation.personaName;
  String get voiceName => conversation.voiceName;
  String get language => conversation.language;
  DateTime get startedAt => conversation.startedAt;
  int get turnCount => conversation.turnCount;
  int get durationSeconds => conversation.durationSeconds;
  String get preview => conversation.preview;
}

/// Turns stored rows back into the transcript model used by the live session,
/// the history detail view, and the export service—including saved tool calls.
List<TranscriptEntry> toTranscriptEntries(List<ConversationMessage> messages) {
  return messages.map((m) {
    final decoded = decodeStoredMessageContent(m.content);
    return TranscriptEntry(
      speaker: m.speaker,
      text: decoded.text,
      timestamp: m.timestamp,
      actions: decoded.actions,
    );
  }).toList();
}

/// Reads and writes persisted conversation history.
class ConversationRepository {
  ConversationRepository(this._db);

  final AppDatabase _db;

  static const int _previewLength = 90;

  AppDatabase get database => _db;

  /// Inserts a new conversation row and returns its id.
  Future<int> startConversation({
    required DateTime startedAt,
    required String personaId,
    required String personaName,
    required String voiceId,
    required String voiceName,
    required String language,
    Persona? persona,
  }) {
    return _db
        .into(_db.conversations)
        .insert(
          ConversationsCompanion.insert(
            startedAt: startedAt,
            personaId: Value(personaId),
            personaName: Value(personaName),
            personaSnapshot: Value(
              persona == null ? null : jsonEncode(persona.toJson()),
            ),
            voiceId: Value(voiceId),
            voiceName: Value(voiceName),
            language: Value(language),
          ),
        );
  }

  /// Captures a legacy chat's persona or an explicitly chosen replacement.
  Future<void> saveConversationPersona(int id, Persona persona) async {
    await (_db.update(_db.conversations)..where((c) => c.id.equals(id))).write(
      ConversationsCompanion(
        personaId: Value(persona.id),
        personaName: Value(persona.name),
        personaSnapshot: Value(jsonEncode(persona.toJson())),
      ),
    );
  }

  static Persona? savedPersona(Conversation conversation) {
    final snapshot = conversation.personaSnapshot;
    if (snapshot == null) return null;
    try {
      final persona = Persona.fromJson(
        jsonDecode(snapshot) as Map<String, dynamic>,
      );
      if (persona.id != conversation.personaId ||
          persona.name.trim().isEmpty ||
          persona.systemPrompt.trim().isEmpty) {
        return null;
      }
      return persona;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  /// Records one turn. [sequence] must keep increasing per conversation.
  ///
  /// The conversation's turn count and preview are refreshed here rather than
  /// only at the end of the call, so a call interrupted by a crash or a killed
  /// app is still represented correctly in the history list.
  Future<int> appendMessage({
    required int conversationId,
    required Speaker speaker,
    required String content,
    required DateTime timestamp,
    required int sequence,
    List<AgentActionRecord> actions = const [],
  }) async {
    final encoded = encodeStoredMessageContent(content, actions);
    final id = await _db
        .into(_db.conversationMessages)
        .insert(
          ConversationMessagesCompanion.insert(
            conversationId: conversationId,
            sequence: sequence,
            speaker: speaker,
            content: encoded,
            timestamp: timestamp,
          ),
        );
    await _refreshSummary(conversationId);
    return id;
  }

  /// Replaces the text (and optional tool action records) of an existing turn.
  ///
  /// Live transcripts and tool status updates arrive incrementally for a turn,
  /// so the row created when a turn starts is rewritten in place as more text
  /// or tool outcomes arrive.
  Future<void> updateMessageContent({
    required int messageId,
    required String content,
    List<AgentActionRecord> actions = const [],
  }) async {
    final encoded = encodeStoredMessageContent(content, actions);
    await (_db.update(_db.conversationMessages)
          ..where((m) => m.id.equals(messageId)))
        .write(ConversationMessagesCompanion(content: Value(encoded)));
  }

  /// Reopens a saved chat for another call without changing its first-call metadata.
  Future<bool> resumeConversation(int conversationId) async {
    final changed =
        await (_db.update(_db.conversations)
              ..where((c) => c.id.equals(conversationId)))
            .write(const ConversationsCompanion(endedAt: Value(null)));
    return changed != 0;
  }

  /// Marks the conversation as paused and stores its duration.
  ///
  /// [callDuration] adds just the latest call's active time when a chat spans
  /// multiple calls. Existing callers can still finalize a single call by date.
  Future<void> finishConversation({
    required int conversationId,
    required DateTime endedAt,
    Duration? callDuration,
  }) async {
    final row = await conversationById(conversationId);
    if (row == null) return;

    final seconds = callDuration == null
        ? endedAt.difference(row.startedAt).inSeconds
        : row.durationSeconds + callDuration.inSeconds;
    await (_db.update(
      _db.conversations,
    )..where((c) => c.id.equals(conversationId))).write(
      ConversationsCompanion(
        endedAt: Value(endedAt),
        durationSeconds: Value(seconds < 0 ? 0 : seconds),
      ),
    );
    await _refreshSummary(conversationId);
  }

  /// Newest conversation first. When [query] is not blank, only conversations
  /// with at least one turn containing it are returned, each annotated with the
  /// matching excerpt.
  Stream<List<ConversationSummary>> watchConversations({
    String query = '',
    int? limit,
  }) {
    final trimmed = query.trim();

    if (trimmed.isEmpty) {
      final select = _db.select(_db.conversations)
        ..orderBy([(c) => OrderingTerm.desc(c.startedAt)]);
      if (limit != null) {
        select.limit(limit);
      }
      return select.watch().map(
        (rows) =>
            rows.map((row) => ConversationSummary(conversation: row)).toList(),
      );
    }

    final joined =
        _db.select(_db.conversations).join([
            innerJoin(
              _db.conversationMessages,
              _db.conversationMessages.conversationId.equalsExp(
                _db.conversations.id,
              ),
            ),
          ])
          ..where(_db.conversationMessages.content.contains(trimmed))
          ..orderBy([
            OrderingTerm.desc(_db.conversations.startedAt),
            OrderingTerm.asc(_db.conversationMessages.sequence),
          ]);

    return joined.watch().map((rows) {
      final byConversation = <int, ConversationSummary>{};
      for (final row in rows) {
        final conversation = row.readTable(_db.conversations);
        if (byConversation.containsKey(conversation.id)) continue;
        final message = row.readTable(_db.conversationMessages);
        final decoded = decodeStoredMessageContent(message.content);
        final cleanText = decoded.text.trim().isNotEmpty
            ? decoded.text
            : (decoded.actions.isNotEmpty
                ? decoded.actions.first.summary
                : '');
        byConversation[conversation.id] = ConversationSummary(
          conversation: conversation,
          matchSnippet: _snippet(cleanText, trimmed),
        );
        if (limit != null && byConversation.length >= limit) break;
      }
      return byConversation.values.toList();
    });
  }

  Future<List<ConversationMessage>> messagesFor(int conversationId) {
    final query = _db.select(_db.conversationMessages)
      ..where((m) => m.conversationId.equals(conversationId))
      ..orderBy([(m) => OrderingTerm.asc(m.sequence)]);
    return query.get();
  }

  Future<Conversation?> conversationById(int id) {
    final query = _db.select(_db.conversations)..where((c) => c.id.equals(id));
    return query.getSingleOrNull();
  }

  /// Number of stored turns, used to keep [Conversations.turnCount] in sync.
  Future<int> countMessages(int conversationId) async {
    final count = _db.conversationMessages.id.count();
    final query = _db.selectOnly(_db.conversationMessages)
      ..addColumns([count])
      ..where(_db.conversationMessages.conversationId.equals(conversationId));
    final row = await query.getSingle();
    return row.read(count) ?? 0;
  }

  /// Deletes the conversation and (via cascade) its turns.
  Future<void> deleteConversation(int conversationId) async {
    await (_db.delete(
      _db.conversations,
    )..where((c) => c.id.equals(conversationId))).go();
  }

  Future<void> deleteAllConversations() async {
    await _db.delete(_db.conversations).go();
  }

  Future<int> countConversations() async {
    final count = _db.conversations.id.count();
    final query = _db.selectOnly(_db.conversations)..addColumns([count]);
    final row = await query.getSingle();
    return row.read(count) ?? 0;
  }

  Future<void> _refreshSummary(int conversationId) async {
    final messages = await messagesFor(conversationId);
    await (_db.update(
      _db.conversations,
    )..where((c) => c.id.equals(conversationId))).write(
      ConversationsCompanion(
        turnCount: Value(messages.length),
        preview: Value(_previewFor(messages)),
      ),
    );
  }

  /// Prefers the assistant's opening line, which reads better as a preview than
  /// the user's first question.
  static String _previewFor(List<ConversationMessage> messages) {
    if (messages.isEmpty) return '';
    String extractText(ConversationMessage m) {
      final decoded = decodeStoredMessageContent(m.content);
      if (decoded.text.trim().isNotEmpty) return decoded.text;
      if (decoded.actions.isNotEmpty) return decoded.actions.first.summary;
      return '';
    }

    final opening = messages.firstWhere(
      (m) => m.speaker == Speaker.assistant && extractText(m).isNotEmpty,
      orElse: () => messages.first,
    );
    return _collapse(extractText(opening));
  }

  static String _collapse(String text) {
    final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return flat.length <= _previewLength
        ? flat
        : '${flat.substring(0, _previewLength).trimRight()}…';
  }

  /// Excerpt of [content] centred on the first case-insensitive [needle].
  static String _snippet(String content, String needle, {int radius = 40}) {
    final flat = content.replaceAll(RegExp(r'\s+'), ' ').trim();
    final index = flat.toLowerCase().indexOf(needle.toLowerCase());
    if (index < 0) return _collapse(flat);

    final start = (index - radius).clamp(0, flat.length);
    final end = (index + needle.length + radius).clamp(0, flat.length);
    final buffer = StringBuffer();
    if (start > 0) buffer.write('…');
    buffer.write(flat.substring(start, end).trim());
    if (end < flat.length) buffer.write('…');
    return buffer.toString();
  }
}
