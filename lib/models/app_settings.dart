import 'package:flutter/material.dart';
import 'persona.dart';

class AppSettings {
  final String? apiKey;
  final String selectedVoiceId;
  final ThemeMode themeMode;
  final String language;
  final String selectedPersonaId;
  final List<Persona> customPersonas;

  /// The saved version used by an open chat. Never added back to the library
  /// or persisted as a custom persona when its original has been deleted.
  final Persona? conversationPersona;

  /// Defaults to `true` before async settings finish loading so returning users
  /// never see an onboarding flash on startup.
  final bool hasSeenOnboarding;

  const AppSettings({
    this.apiKey,
    this.selectedVoiceId = 'puck',
    this.themeMode = ThemeMode.dark,
    this.language = 'English (US)',
    this.selectedPersonaId = 'assistant',
    this.customPersonas = const [],
    this.conversationPersona,
    this.hasSeenOnboarding = true,
  });

  AppSettings copyWith({
    String? apiKey,
    String? selectedVoiceId,
    ThemeMode? themeMode,
    String? language,
    String? selectedPersonaId,
    List<Persona>? customPersonas,
    Persona? conversationPersona,
    bool clearConversationPersona = false,
    bool? hasSeenOnboarding,
  }) {
    return AppSettings(
      apiKey: apiKey ?? this.apiKey,
      selectedVoiceId: selectedVoiceId ?? this.selectedVoiceId,
      themeMode: themeMode ?? this.themeMode,
      language: language ?? this.language,
      selectedPersonaId: selectedPersonaId ?? this.selectedPersonaId,
      customPersonas: customPersonas ?? this.customPersonas,
      conversationPersona: clearConversationPersona
          ? null
          : conversationPersona ?? this.conversationPersona,
      hasSeenOnboarding: hasSeenOnboarding ?? this.hasSeenOnboarding,
    );
  }

  bool get hasApiKey => apiKey != null && apiKey!.isNotEmpty;
}
