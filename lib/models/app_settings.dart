import 'package:flutter/material.dart';
import 'package:velora/models/persona.dart';

class AppSettings {
  final String? apiKey;
  final String selectedVoiceId;
  final ThemeMode themeMode;
  final String language;
  final String selectedPersonaId;
  final List<Persona> customPersonas;

  const AppSettings({
    this.apiKey,
    this.selectedVoiceId = 'puck',
    this.themeMode = ThemeMode.dark,
    this.language = 'English (US)',
    this.selectedPersonaId = 'kindergarten_teacher',
    this.customPersonas = const [],
  });

  AppSettings copyWith({
    String? apiKey,
    String? selectedVoiceId,
    ThemeMode? themeMode,
    String? language,
    String? selectedPersonaId,
    List<Persona>? customPersonas,
  }) {
    return AppSettings(
      apiKey: apiKey ?? this.apiKey,
      selectedVoiceId: selectedVoiceId ?? this.selectedVoiceId,
      themeMode: themeMode ?? this.themeMode,
      language: language ?? this.language,
      selectedPersonaId: selectedPersonaId ?? this.selectedPersonaId,
      customPersonas: customPersonas ?? this.customPersonas,
    );
  }

  bool get hasApiKey => apiKey != null && apiKey!.isNotEmpty;
}
