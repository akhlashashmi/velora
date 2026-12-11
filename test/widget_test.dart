import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:velora/app.dart';
import 'package:velora/data/conversation_repository.dart';
import 'package:velora/data/database.dart';
import 'package:velora/models/session_state.dart';
import 'package:velora/providers/history_provider.dart';
import 'package:velora/providers/session_provider.dart';
import 'package:velora/providers/settings_provider.dart';
import 'package:velora/screens/home_screen.dart';
import 'package:velora/services/settings_service.dart';

void main() {
  testWidgets(
    'drawer uses clean preview rows, pagination, and New conversation action',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'onboarding_seen': true,
        'agent_feature_intro_v1_seen': true,
      });
      final conversations = List.generate(
        25,
        (index) => ConversationSummary(
          conversation: Conversation(
            id: index + 1,
            startedAt: DateTime(2026, 11, 30),
            durationSeconds: 0,
            personaId: 'companion',
            personaName: 'Chat ${index + 1}',
            voiceId: 'puck',
            voiceName: 'Puck',
            language: 'English (US)',
            turnCount: 1,
            preview: 'Conversation preview ${index + 1}',
          ),
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            paginatedDrawerConversationsProvider.overrideWith(
              (ref, limit) => Stream.value(conversations.take(limit).toList()),
            ),
            sessionProvider.overrideWith(_DrawerTestSession.new),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final first = find.byKey(const ValueKey('drawer-conversation-1'));
      final second = find.byKey(const ValueKey('drawer-conversation-2'));
      expect(tester.getSize(first).height, lessThanOrEqualTo(60));
      expect(tester.getTopLeft(second).dy - tester.getBottomLeft(first).dy, 0.0);

      final selected = tester.widget<Semantics>(
        find.ancestor(of: second, matching: find.byType(Semantics)).first,
      );
      expect(selected.properties.selected, isTrue);

      // No repeated persona headings on conversation rows.
      expect(find.text('Chat 1'), findsNothing);
      expect(find.text('Conversation preview 1'), findsOneWidget);
      expect(find.byKey(const ValueKey('drawer-new-conversation')), findsOneWidget);
      expect(find.text('New'), findsOneWidget);

      // Scroll past the first page (20 items) to verify pagination loads page 2.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('drawer-conversation-25')),
        240,
        scrollable: find.descendant(
          of: find.byType(Drawer),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('Conversation preview 25'), findsOneWidget);
      expect(find.text('New chat'), findsNothing);
      expect(find.text('Settings'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Velora uses its name on launch and as the home drawer button', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'onboarding_seen': true,
      'agent_feature_intro_v1_seen': true,
    });
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsServiceProvider.overrideWithValue(
            SettingsService(secureStorage: _FakeSecureStorage()),
          ),
          paginatedDrawerConversationsProvider.overrideWith(
            (ref, limit) => Stream.value([]),
          ),
        ],
        child: const VeloraApp(),
      ),
    );
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).title,
      'Velora',
    );
    expect(find.text('Velora'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 500));

    final title = find.widgetWithText(TextButton, 'Velora AI');
    expect(title, findsOneWidget);
    expect(
      find.descendant(of: title, matching: find.byType(Icon)),
      findsNothing,
    );
    await tester.tap(title);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester.state<ScaffoldState>(find.byType(Scaffold)).isDrawerOpen,
      isTrue,
    );
    expect(find.text('New'), findsOneWidget);
    expect(find.text('New chat'), findsNothing);
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Your conversations will appear here.'), findsOneWidget);
  });
}

class _DrawerTestSession extends SessionNotifier {
  @override
  SessionState build() => const SessionState(conversationId: 2);
}

class _FakeSecureStorage extends FlutterSecureStorage {
  final Map<String, String> store = {};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => store[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      store.remove(key);
    } else {
      store[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => store.remove(key);
}
