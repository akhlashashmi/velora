import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velora/app.dart';
import 'package:velora/providers/history_provider.dart';
import 'package:velora/providers/settings_provider.dart';
import 'package:velora/screens/home_screen.dart';
import 'package:velora/screens/onboarding_screen.dart';
import 'package:velora/services/settings_service.dart';

void main() {
  testWidgets(
    'new users complete onboarding setup and land on HomeScreen',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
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

      // Wait for SplashScreen timer (1200ms) + transition
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(find.text('Talk Naturally.\nInterrupt Anytime.'), findsOneWidget);
      expect(find.text('1 / 7'), findsOneWidget);

      for (var page = 1; page < 4; page++) {
        await tester.tap(find.byKey(const ValueKey('onboarding-next')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }
      expect(find.text('Your System\nAssistant.'), findsOneWidget);
      expect(find.text('4 / 7'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('onboarding-next')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('5 / 7'), findsOneWidget);
      expect(find.text('Agent Actions'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('onboarding-next')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('6 / 7'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('onboarding-next')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('7 / 7'), findsOneWidget);
      await tester.tap(find.text(
        'I understand voice and text go directly to Google Gemini using my key, and my data stays on this device.',
      ));
      await tester.tap(find.byKey(const ValueKey('onboarding-next')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('onboarding_seen'), isTrue);
    },
  );

  testWidgets('voice and chat only onboarding completes without an API key', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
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

    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(OnboardingScreen), findsOneWidget);

    for (var page = 0; page < 4; page++) {
      await tester.tap(find.byKey(const ValueKey('onboarding-next')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
    await tester.tap(find.text('Voice & Chat Only'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text(
      'I understand voice and text go directly to Google Gemini using my key, and my data stays on this device.',
    ));
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(OnboardingScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('onboarding_seen'), isTrue);
  });

  testWidgets('returning users skip OnboardingScreen and land on HomeScreen', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'onboarding_seen': true, 'agent_feature_intro_v1_seen': true});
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

    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(OnboardingScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });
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
