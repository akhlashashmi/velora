import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velora/services/settings_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeSecureStorage secure;
  late SettingsService service;

  const apiKeyKey = 'gemini_api_key';

  setUp(() {
    secure = _FakeSecureStorage();
    service = SettingsService(secureStorage: secure);
    SharedPreferences.setMockInitialValues({});
  });

  group('SettingsService API key storage', () {
    test(
      'saveApiKey writes to secure storage and never to plaintext prefs',
      () async {
        await service.saveApiKey('  AIza-secure-key  ');

        expect(secure.store[apiKeyKey], 'AIza-secure-key');
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(apiKeyKey), isNull);
      },
    );

    test('saveApiKey with an empty value removes the stored key', () async {
      await service.saveApiKey('AIza-secure-key');
      await service.saveApiKey('   ');

      expect(secure.store.containsKey(apiKeyKey), isFalse);
      final settings = await service.loadSettings();
      expect(settings.hasApiKey, isFalse);
    });

    test('readApiKey returns the securely stored key', () async {
      secure.store[apiKeyKey] = 'AIza-secure-key';

      expect(await service.readApiKey(), 'AIza-secure-key');
    });

    test(
      'loadSettings migrates a legacy plaintext key and clears it',
      () async {
        SharedPreferences.setMockInitialValues({
          apiKeyKey: 'AIza-legacy-key',
          'selected_voice_id': 'kore',
        });

        final settings = await service.loadSettings();

        expect(settings.apiKey, 'AIza-legacy-key');
        expect(settings.hasApiKey, isTrue);
        expect(settings.selectedVoiceId, 'kore');
        // The key now lives in secure storage only.
        expect(secure.store[apiKeyKey], 'AIza-legacy-key');
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(apiKeyKey), isNull);
      },
    );

    test(
      'loadSettings keeps other settings when no key was ever saved',
      () async {
        SharedPreferences.setMockInitialValues({
          'theme_mode': ThemeMode.light.name,
          'language': 'French (FR)',
        });

        final settings = await service.loadSettings();

        expect(settings.apiKey, isNull);
        expect(settings.themeMode, ThemeMode.light);
        expect(settings.language, 'French (FR)');
        expect(secure.store, isEmpty);
      },
    );

    test('a stored secure key wins over a stale plaintext copy', () async {
      secure.store[apiKeyKey] = 'AIza-current-key';
      SharedPreferences.setMockInitialValues({apiKeyKey: 'AIza-stale-key'});

      final settings = await service.loadSettings();

      expect(settings.apiKey, 'AIza-current-key');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(apiKeyKey), isNull);
    });

    test('a migrated key survives a subsequent load', () async {
      SharedPreferences.setMockInitialValues({apiKeyKey: 'AIza-legacy-key'});

      await service.loadSettings();
      final secondLoad = await service.loadSettings();

      expect(secondLoad.apiKey, 'AIza-legacy-key');
    });
  });
}

/// An in-memory stand-in for [FlutterSecureStorage] so tests can assert where
/// the API key actually lands.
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
