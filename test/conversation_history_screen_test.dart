import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/data/conversation_repository.dart';
import 'package:velora/data/database.dart';
import 'package:velora/providers/history_provider.dart';
import 'package:velora/screens/conversation_history_screen.dart';

/// Widget tests for the history screen.
///
/// The live drift database is deliberately *not* used here: sqlite needs the real
/// event loop, which forces `runAsync`, which in turn lets google_fonts attempt a
/// network fetch that fails inside the test environment. Instead the history
/// stream is overridden with in-memory data, so these tests focus on what the
/// screen is responsible for — rendering saved conversations, grouping by date,
/// forwarding the search query, and the empty states.
///
/// The query layer itself (search, cascade delete, turn counts, previews) is
/// covered against a real in-memory database in `conversation_repository_test.dart`.
void main() {
  Conversation conversationOf({
    required int id,
    required String personaId,
    required String personaName,
    required String voiceName,
    required String preview,
    required DateTime startedAt,
    int turnCount = 1,
    int durationSeconds = 90,
  }) {
    return Conversation(
      id: id,
      startedAt: startedAt,
      durationSeconds: durationSeconds,
      personaId: personaId,
      personaName: personaName,
      voiceId: 'puck',
      voiceName: voiceName,
      language: 'English (US)',
      turnCount: turnCount,
      preview: preview,
    );
  }

  /// Mirrors the repository's search so the screen's query wiring is observable.
  Stream<List<ConversationSummary>> filtered(
    List<ConversationSummary> data,
    String query,
  ) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return Stream.value(data);
    return Stream.value([
      for (final summary in data)
        if (summary.conversation.preview.toLowerCase().contains(needle))
          ConversationSummary(
            conversation: summary.conversation,
            matchSnippet: summary.conversation.preview,
          ),
    ]);
  }

  /// Bounded pumps. List cards animate in, and a card built on the final frame
  /// leaves a pending timer behind, so a few frames are needed to let those
  /// timers fire — while still avoiding `pumpAndSettle`, which never settles
  /// around the progress indicator.
  Future<void> settleList(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpHistory(
    WidgetTester tester,
    List<ConversationSummary> data,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          conversationHistoryProvider.overrideWith(
            (ref, query) => filtered(data, query),
          ),
        ],
        child: const MaterialApp(home: ConversationHistoryScreen()),
      ),
    );
    await settleList(tester);
  }

  ConversationSummary summaryOf(Conversation conversation) =>
      ConversationSummary(conversation: conversation);

  testWidgets('shows an empty state when nothing is saved', (tester) async {
    await pumpHistory(tester, const []);

    expect(find.text('No conversations yet'), findsOneWidget);
  });

  testWidgets('lists a saved conversation with its metadata', (tester) async {
    await pumpHistory(tester, [
      summaryOf(
        conversationOf(
          id: 1,
          personaId: 'primary_teacher',
          personaName: 'Primary School Teacher',
          voiceName: 'Aoede',
          preview: 'Saturn has rings made of ice and rock!',
          startedAt: DateTime.now(),
          turnCount: 4,
          durationSeconds: 150,
        ),
      ),
    ]);

    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Primary School Teacher'), findsOneWidget);
    expect(find.textContaining('Aoede'), findsOneWidget);
    expect(find.textContaining('4 turns'), findsOneWidget);
    expect(find.textContaining('2m 30s'), findsOneWidget);
    expect(find.textContaining('Saturn has rings'), findsOneWidget);
  });

  testWidgets('groups conversations under date headers', (tester) async {
    final now = DateTime.now();
    await pumpHistory(tester, [
      summaryOf(
        conversationOf(
          id: 1,
          personaId: 'companion',
          personaName: 'Companion',
          voiceName: 'Puck',
          preview: 'Today chat',
          startedAt: now,
        ),
      ),
      summaryOf(
        conversationOf(
          id: 2,
          personaId: 'companion',
          personaName: 'Companion',
          voiceName: 'Puck',
          preview: 'Older chat',
          startedAt: now.subtract(const Duration(days: 1)),
        ),
      ),
    ]);

    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
  });

  testWidgets('forwards the search query and narrows the list', (tester) async {
    await pumpHistory(tester, [
      summaryOf(
        conversationOf(
          id: 1,
          personaId: 'primary_teacher',
          personaName: 'Primary School Teacher',
          voiceName: 'Aoede',
          preview: 'Why does Saturn have rings?',
          startedAt: DateTime(2026, 9, 24, 9),
        ),
      ),
      summaryOf(
        conversationOf(
          id: 2,
          personaId: 'companion',
          personaName: 'Companion',
          voiceName: 'Puck',
          preview: 'Let us talk about volcanoes instead.',
          startedAt: DateTime(2026, 9, 23, 9),
        ),
      ),
    ]);

    expect(find.text('Primary School Teacher'), findsOneWidget);
    expect(find.text('Companion'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'saturn');
    await settleList(tester);

    expect(find.text('Primary School Teacher'), findsOneWidget);
    expect(find.text('Companion'), findsNothing);
  });

  testWidgets('explains when a search matches nothing', (tester) async {
    await pumpHistory(tester, [
      summaryOf(
        conversationOf(
          id: 1,
          personaId: 'companion',
          personaName: 'Companion',
          voiceName: 'Puck',
          preview: 'Let us talk about volcanoes instead.',
          startedAt: DateTime.now(),
        ),
      ),
    ]);

    await tester.enterText(find.byType(TextField), 'quantum');
    await settleList(tester);

    expect(find.text('No matches found'), findsOneWidget);
    expect(find.text('Companion'), findsNothing);
  });

  testWidgets(
    'search bar hides when scrolling up and returns on scroll down',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final items = List.generate(
        15,
        (i) => summaryOf(
          conversationOf(
            id: i + 1,
            personaId: 'companion',
            personaName: 'Companion ${i + 1}',
            voiceName: 'Puck',
            preview: 'Conversation preview ${i + 1}',
            startedAt: DateTime.now().subtract(Duration(minutes: i)),
          ),
        ),
      );
      await pumpHistory(tester, items);

      final searchFinder = find.byType(TextField);
      expect(searchFinder, findsOneWidget);
      final initialTop = tester.getTopLeft(searchFinder).dy;

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -260));
      await tester.pumpAndSettle();
      expect(searchFinder, findsNothing);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, 120));
      await tester.pumpAndSettle();
      expect(searchFinder, findsOneWidget);
      expect(tester.getTopLeft(searchFinder).dy, closeTo(initialTop, 1.0));
    },
  );
}
