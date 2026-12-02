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
    'new users route from splash to dedicated OnboardingScreen, step through 4 hooks, and land on HomeScreen',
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
      expect(find.text('Live. Interruptible. Real.'), findsOneWidget);
      expect(find.text('1 / 4'), findsOneWidget);

      // Page 2
      await tester.tap(find.byKey(const ValueKey('onboarding-next')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Any Mind You Imagine.'), findsOneWidget);
      expect(find.text('2 / 4'), findsOneWidget);

      // Page 3
      await tester.tap(find.byKey(const ValueKey('onboarding-next')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('30 Voices. Any Language.'), findsOneWidget);
      expect(find.text('3 / 4'), findsOneWidget);

      // Page 4
      await tester.tap(find.byKey(const ValueKey('onboarding-next')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Your System Assistant.'), findsOneWidget);
      expect(find.text('4 / 4'), findsOneWidget);
      expect(find.text('Start Talking'), findsOneWidget);
      expect(find.byKey(const ValueKey('onboarding-setup-key')), findsOneWidget);

      // Complete onboarding -> HomeScreen
      await tester.tap(find.byKey(const ValueKey('onboarding-next')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('onboarding_seen'), isTrue);
    },
  );

  testWidgets('skipping OnboardingScreen goes to HomeScreen and persists flag', (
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

    await tester.tap(find.byKey(const ValueKey('onboarding-skip')));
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
    SharedPreferences.setMockInitialValues({'onboarding_seen': true});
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
