import 'dart:convert';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velora/models/app_settings.dart';
import 'package:velora/models/persona.dart';

class SettingsService {
  static const String _logName = 'SettingsService';
  static const _apiKeyKey = 'gemini_api_key';
  static const _voiceIdKey = 'selected_voice_id';
  static const _themeModeKey = 'theme_mode';
  static const _languageKey = 'language';
  static const _selectedPersonaKey = 'selected_persona_id';
  static const _customPersonasKey = 'custom_personas';

  Future<AppSettings> loadSettings() async {
    developer.log('Loading app settings from SharedPreferences', name: _logName);
    final prefs = await SharedPreferences.getInstance();
    final apiKey = prefs.getString(_apiKeyKey);
    final voiceId = prefs.getString(_voiceIdKey) ?? 'puck';
    final themeStr = prefs.getString(_themeModeKey);
    final lang = prefs.getString(_languageKey) ?? 'English (US)';
    final selectedPersonaId = prefs.getString(_selectedPersonaKey) ?? 'companion';
    
    final customPersonasJsonStr = prefs.getString(_customPersonasKey);
    List<Persona> customPersonas = [];
    if (customPersonasJsonStr != null) {
      try {
        final List<dynamic> jsonList = jsonDecode(customPersonasJsonStr);
        customPersonas = jsonList.map((e) => Persona.fromJson(e)).toList();
      } catch (e) {
        developer.log('Failed to parse custom personas', name: _logName, error: e);
      }
    }

    final hasKey = apiKey != null && apiKey.trim().isNotEmpty;
    developer.log(
      'Settings loaded (hasApiKey: $hasKey, voiceId: $voiceId, theme: ${themeStr ?? "dark"}, language: $lang, persona: $selectedPersonaId)',
      name: _logName,
    );

    return AppSettings(
      apiKey: apiKey,
      selectedVoiceId: voiceId,
      themeMode: _parseThemeMode(themeStr),
      language: lang,
      selectedPersonaId: selectedPersonaId,
      customPersonas: customPersonas,
    );
  }

  Future<void> saveApiKey(String apiKey) async {
    final trimmed = apiKey.trim();
    developer.log('Saving updated Gemini API key to SharedPreferences', name: _logName);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_apiKeyKey, trimmed);
  }

  Future<void> saveVoiceId(String voiceId) async {
    developer.log('Saving selected voice ID "$voiceId" to SharedPreferences', name: _logName);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_voiceIdKey, voiceId);
  }

  Future<void> saveThemeMode(ThemeMode mode) async {
    developer.log('Saving theme mode "${mode.name}" to SharedPreferences', name: _logName);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeModeKey, mode.name);
  }

  Future<void> saveLanguage(String language) async {
    developer.log('Saving language "$language" to SharedPreferences', name: _logName);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_languageKey, language);
  }
  
  Future<void> saveSelectedPersonaId(String personaId) async {
    developer.log('Saving selected persona ID "$personaId" to SharedPreferences', name: _logName);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_selectedPersonaKey, personaId);
  }

  Future<void> saveCustomPersonas(List<Persona> personas) async {
    developer.log('Saving custom personas to SharedPreferences', name: _logName);
    final prefs = await SharedPreferences.getInstance();
    final jsonList = personas.map((p) => p.toJson()).toList();
    await prefs.setString(_customPersonasKey, jsonEncode(jsonList));
  }

  ThemeMode _parseThemeMode(String? value) {
    switch (value) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
      default:
        return ThemeMode.dark;
    }
  }
}
