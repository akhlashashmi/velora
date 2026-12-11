import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/conversation_repository.dart';
import '../data/database.dart';

/// Single database handle for the app's lifetime. Drift opens the underlying
/// file lazily, so reading this provider does not touch disk.
final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(() => db.close());
  return db;
});

final conversationRepositoryProvider = Provider<ConversationRepository>((ref) {
  return ConversationRepository(ref.watch(databaseProvider));
});

/// Saved conversations, newest first. A non-blank [query] filters by turn text
/// and annotates each result with the matching excerpt.
final conversationHistoryProvider =
    StreamProvider.family<List<ConversationSummary>, String>((ref, query) {
  return ref
      .watch(conversationRepositoryProvider)
      .watchConversations(query: query);
});

/// Paginated conversation history supporting optional full-text search query.
final paginatedConversationHistoryProvider = StreamProvider.family<
    List<ConversationSummary>, ({String query, int limit})>((ref, args) {
  return ref
      .watch(conversationRepositoryProvider)
      .watchConversations(query: args.query, limit: args.limit);
});

/// Paginated recent conversations for the home drawer, keeping the previous
/// page visible while loading more so the drawer never flashes a spinner.
final paginatedDrawerConversationsProvider =
    StreamProvider.family<List<ConversationSummary>, int>((ref, limit) {
  return ref
      .watch(conversationRepositoryProvider)
      .watchConversations(limit: limit);
});

/// Turns of a single saved conversation, oldest first.
final conversationMessagesProvider =
    FutureProvider.family<List<ConversationMessage>, int>((ref, id) {
  return ref.watch(conversationRepositoryProvider).messagesFor(id);
});

/// Metadata of a single saved conversation.
final conversationByIdProvider = FutureProvider.family<Conversation?, int>(
  (ref, id) {
    return ref.watch(conversationRepositoryProvider).conversationById(id);
  },
);

/// Total number of saved conversations, for the settings subtitle.
final conversationCountProvider = FutureProvider<int>((ref) {
  return ref.watch(conversationRepositoryProvider).countConversations();
});
