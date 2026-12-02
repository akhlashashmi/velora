import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:velora/models/app_settings.dart';
import 'package:velora/models/persona.dart';
import 'package:velora/models/session_state.dart';
import 'package:velora/providers/session_provider.dart';
import 'package:velora/providers/settings_provider.dart';
import 'package:velora/widgets/open_saved_conversation.dart';

void main() {
  Future<(_MissingSession, ProviderContainer)> pumpDialog(
    WidgetTester tester, {
    bool largeText = false,
  }) async {
    final session = _MissingSession();
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(() => session),
        settingsProvider.overrideWith(_TestSettings.new),
      ],
    );
    addTearDown(container.dispose);
    final router = GoRouter(
      initialLocation: '/history',
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, _) => const Scaffold(body: Text('Main assistant')),
        ),
        GoRoute(
          path: '/history',
          builder: (_, _) => Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                return TextButton(
                  onPressed: () => openSavedConversation(context, ref, 7),
                  child: const Text('Open saved chat'),
                );
              },
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(largeText ? 1.8 : 1)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open saved chat'));
    await tester.pumpAndSettle();
    return (session, container);
  }

  testWidgets(
    'missing persona can be cancelled without opening a different assistant',
    (tester) async {
      final (session, container) = await pumpDialog(tester);
      expect(find.text('Choose a persona to continue'), findsOneWidget);
      expect(find.textContaining('Your messages are safe.'), findsOneWidget);
      // Another tap cannot open a second dialog while a choice is pending.
      expect(container.read(openingSavedConversationProvider), 7);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(session.calls, 1);
      expect(find.text('Open saved chat'), findsOneWidget);
      expect(container.read(openingSavedConversationProvider), isNull);
    },
  );

  testWidgets('choosing a replacement opens the main assistant', (
    tester,
  ) async {
    final (session, container) = await pumpDialog(tester);
    await tester.tap(find.text('Personal Assistant'));
    await tester.pumpAndSettle();
    expect(session.replacement, 'assistant');
    expect(session.calls, 2);
    expect(find.text('Main assistant'), findsOneWidget);
    expect(container.read(openingSavedConversationProvider), isNull);
  });

  testWidgets(
    'the persona choice remains scrollable with large text and many personas',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final (session, _) = await pumpDialog(tester, largeText: true);
      await tester.scrollUntilVisible(
        find.text('Persona 19'),
        160,
        scrollable: find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(find.text('Persona 19'));
      await tester.pumpAndSettle();
      expect(session.replacement, 'custom_19');
      expect(tester.takeException(), isNull);
    },
  );
}

class _MissingSession extends SessionNotifier {
  int calls = 0;
  String? replacement;
  @override
  SessionState build() => const SessionState();

  @override
  Future<bool> openConversation(int id, {String? replacementPersonaId}) async {
    calls++;
    if (replacementPersonaId == null) {
      throw const MissingConversationPersona('Deleted persona');
    }
    replacement = replacementPersonaId;
    return true;
  }
}

class _TestSettings extends SettingsNotifier {
  @override
  AppSettings build() => AppSettings(
    customPersonas: List.generate(
      20,
      (i) => Persona(
        id: 'custom_$i',
        name: 'Persona $i',
        description: 'Custom persona',
        systemPrompt: 'Speak naturally.',
      ),
    ),
  );
}
