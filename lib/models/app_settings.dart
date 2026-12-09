import 'package:flutter/material.dart';
import 'live_model.dart';
import 'persona.dart';

class AppSettings {
  final String? apiKey;
  final String selectedVoiceId;
  final String selectedModelId;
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

  /// Enables agentic tool calling during live voice & text sessions.
  final bool agentToolsEnabled;

  /// Specific tool IDs disabled by the user.
  final List<String> disabledToolIds;

  const AppSettings({
    this.apiKey,
    this.selectedVoiceId = 'ursa',
    this.selectedModelId = LiveModelOption.defaultId,
    this.themeMode = ThemeMode.dark,
    this.language = 'English (US)',
    this.selectedPersonaId = 'assistant',
    this.customPersonas = const [],
    this.conversationPersona,
    this.hasSeenOnboarding = true,
    this.agentToolsEnabled = true,
    this.disabledToolIds = const [],
  });

  AppSettings copyWith({
    String? apiKey,
    String? selectedVoiceId,
    String? selectedModelId,
    ThemeMode? themeMode,
    String? language,
    String? selectedPersonaId,
    List<Persona>? customPersonas,
    Persona? conversationPersona,
    bool clearConversationPersona = false,
    bool? hasSeenOnboarding,
    bool? agentToolsEnabled,
    List<String>? disabledToolIds,
  }) {
    return AppSettings(
      apiKey: apiKey ?? this.apiKey,
      selectedVoiceId: selectedVoiceId ?? this.selectedVoiceId,
      selectedModelId: selectedModelId ?? this.selectedModelId,
      themeMode: themeMode ?? this.themeMode,
      language: language ?? this.language,
      selectedPersonaId: selectedPersonaId ?? this.selectedPersonaId,
      customPersonas: customPersonas ?? this.customPersonas,
      conversationPersona: clearConversationPersona
          ? null
          : conversationPersona ?? this.conversationPersona,
      hasSeenOnboarding: hasSeenOnboarding ?? this.hasSeenOnboarding,
      agentToolsEnabled: agentToolsEnabled ?? this.agentToolsEnabled,
      disabledToolIds: disabledToolIds ?? this.disabledToolIds,
    );
  }

  bool get hasApiKey => apiKey != null && apiKey!.isNotEmpty;
}
