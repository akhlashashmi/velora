import 'dart:convert';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_settings.dart';
import '../models/live_model.dart';
import '../models/persona.dart';

class SettingsService {
  static const String _logName = 'SettingsService';
  static const _apiKeyKey = 'gemini_api_key';
  static const _voiceIdKey = 'selected_voice_id';
  static const _modelIdKey = 'selected_model_id';
  static const _themeModeKey = 'theme_mode';
  static const _languageKey = 'language';
  static const _selectedPersonaKey = 'selected_persona_id';
  static const _customPersonasKey = 'custom_personas';
  static const _onboardingSeenKey = 'onboarding_seen';
  static const _agentIntroSeenKey = 'agent_feature_intro_v1_seen';
  static const _agentToolsEnabledKey = 'agent_tools_enabled';
  static const _disabledToolIdsKey = 'disabled_tool_ids';
  static const _toolConfirmationOverridesKey = 'tool_confirmation_overrides';

  final FlutterSecureStorage _secureStorage;

  SettingsService({FlutterSecureStorage? secureStorage})
    : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  Future<AppSettings> loadSettings() async {
    developer.log(
      'Loading app settings (secure storage for the API key, SharedPreferences for the rest)',
      name: _logName,
    );
    final prefs = await SharedPreferences.getInstance();
    final apiKey = await _migrateLegacyApiKey(prefs);
    final voiceId = prefs.getString(_voiceIdKey) ?? 'ursa';
    final modelId = LiveModelOption.byId(
      prefs.getString(_modelIdKey) ?? LiveModelOption.defaultId,
    ).id;
    final themeStr = prefs.getString(_themeModeKey);
    final lang = prefs.getString(_languageKey) ?? 'English (US)';
    final selectedPersonaId =
        prefs.getString(_selectedPersonaKey) ?? 'assistant';

    final customPersonasJsonStr = prefs.getString(_customPersonasKey);
    List<Persona> customPersonas = [];
    if (customPersonasJsonStr != null) {
      try {
        final List<dynamic> jsonList = jsonDecode(customPersonasJsonStr);
        customPersonas = jsonList.map((e) => Persona.fromJson(e)).toList();
      } catch (e) {
        developer.log(
          'Failed to parse custom personas',
          name: _logName,
          error: e,
        );
      }
    }

    final hasSeenOnboarding = prefs.getBool(_onboardingSeenKey) ?? false;
    final hasSeenAgentIntro = prefs.getBool(_agentIntroSeenKey) ?? false;
    final agentToolsEnabled = prefs.getBool(_agentToolsEnabledKey) ?? true;
    final disabledToolIds =
        prefs.getStringList(_disabledToolIdsKey) ?? const <String>[];
    final toolConfirmationOverrides = <String, bool>{};
    final rawConfirmOverrides = prefs.getString(_toolConfirmationOverridesKey);
    if (rawConfirmOverrides != null && rawConfirmOverrides.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawConfirmOverrides);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            if (entry.key is String && entry.value is bool) {
              toolConfirmationOverrides[entry.key as String] =
                  entry.value as bool;
            }
          }
        }
      } catch (_) {}
    }

    final hasKey = apiKey != null && apiKey.trim().isNotEmpty;
    developer.log(
      'Settings loaded (hasApiKey: $hasKey, voiceId: $voiceId, theme: ${themeStr ?? "dark"}, language: $lang, persona: $selectedPersonaId, onboardingSeen: $hasSeenOnboarding)',
      name: _logName,
    );

    return AppSettings(
      apiKey: apiKey,
      selectedVoiceId: voiceId,
      selectedModelId: modelId,
      themeMode: _parseThemeMode(themeStr),
      language: lang,
      selectedPersonaId: selectedPersonaId,
      customPersonas: customPersonas,
      hasSeenOnboarding: hasSeenOnboarding,
      hasSeenAgentIntro: hasSeenAgentIntro,
      agentToolsEnabled: agentToolsEnabled,
      disabledToolIds: disabledToolIds,
      toolConfirmationOverrides: toolConfirmationOverrides,
    );
  }

  Future<String?> readApiKey() async {
    try {
      final key = await _secureStorage.read(key: _apiKeyKey);
      final trimmed = key?.trim();
      return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    } catch (e) {
      developer.log(
        'Failed to read API key from secure storage',
        name: _logName,
        error: e,
      );
      return null;
    }
  }

  Future<void> saveApiKey(String apiKey) async {
    final trimmed = apiKey.trim();
    developer.log(
      trimmed.isEmpty
          ? 'Removing Gemini API key from secure storage'
          : 'Saving updated Gemini API key to secure storage',
      name: _logName,
    );
    try {
      if (trimmed.isEmpty) {
        await _secureStorage.delete(key: _apiKeyKey);
      } else {
        await _secureStorage.write(key: _apiKeyKey, value: trimmed);
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_apiKeyKey);
    } catch (e) {
      developer.log(
        'Failed to store API key securely',
        name: _logName,
        error: e,
      );
    }
  }

  /// Reads the API key from secure storage, moving a key saved by older app
  /// versions out of plaintext [SharedPreferences] so users keep their key.
  Future<String?> _migrateLegacyApiKey(SharedPreferences prefs) async {
    final secureKey = await readApiKey();
    final legacyKey = prefs.getString(_apiKeyKey)?.trim();

    if (legacyKey == null || legacyKey.isEmpty) return secureKey;

    var migrated = false;
    if (secureKey == null) {
      try {
        await _secureStorage.write(key: _apiKeyKey, value: legacyKey);
        migrated = true;
        developer.log(
          'Migrated plaintext API key to secure storage',
          name: _logName,
        );
      } catch (e) {
        developer.log(
          'Could not migrate plaintext API key',
          name: _logName,
          error: e,
        );
      }
    }

    // Only drop the plaintext copy once it is safely kept elsewhere.
    if (secureKey != null || migrated) {
      await prefs.remove(_apiKeyKey);
    }

    return secureKey ?? legacyKey;
  }

  Future<void> saveVoiceId(String voiceId) async {
    developer.log(
      'Saving selected voice ID "$voiceId" to SharedPreferences',
      name: _logName,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_voiceIdKey, voiceId);
  }

  Future<void> saveThemeMode(ThemeMode mode) async {
    developer.log(
      'Saving theme mode "${mode.name}" to SharedPreferences',
      name: _logName,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeModeKey, mode.name);
  }

  Future<void> saveLanguage(String language) async {
    developer.log(
      'Saving language "$language" to SharedPreferences',
      name: _logName,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_languageKey, language);
  }

  Future<void> saveSelectedPersonaId(String personaId) async {
    developer.log(
      'Saving selected persona ID "$personaId" to SharedPreferences',
      name: _logName,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_selectedPersonaKey, personaId);
  }

  Future<void> saveCustomPersonas(List<Persona> personas) async {
    developer.log(
      'Saving custom personas to SharedPreferences',
      name: _logName,
    );
    final prefs = await SharedPreferences.getInstance();
    final jsonList = personas.map((p) => p.toJson()).toList();
    await prefs.setString(_customPersonasKey, jsonEncode(jsonList));
  }

  Future<void> saveAgentIntroSeen(bool seen) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_agentIntroSeenKey, seen);
  }

  Future<void> saveOnboardingSeen(bool seen) async {
    developer.log(
      'Saving onboarding_seen=$seen to SharedPreferences',
      name: _logName,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_onboardingSeenKey, seen);
  }

  Future<void> saveAgentToolsEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_agentToolsEnabledKey, enabled);
  }

  Future<void> saveDisabledToolIds(List<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_disabledToolIdsKey, ids);
  }

  Future<void> saveToolConfirmationOverrides(Map<String, bool> overrides) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_toolConfirmationOverridesKey, jsonEncode(overrides));
  }

  Future<void> saveModelId(String modelId) async {
    final normalized = LiveModelOption.byId(modelId).id;
    developer.log(
      'Saving model ID "$normalized" to SharedPreferences',
      name: _logName,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_modelIdKey, normalized);
  }

  ThemeMode _parseThemeMode(String? value) {
    switch (value) {
      case 'light':
        return ThemeMode.light;
      case 'system':
        return ThemeMode.system;
      case 'dark':
      default:
        return ThemeMode.dark;
    }
  }
}
