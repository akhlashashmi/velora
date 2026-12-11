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

  /// Defaults to `true` before async settings finish loading so returning users
  /// only see the one-time Agent update intro after settings finish loading.
  final bool hasSeenAgentIntro;

  /// Enables agentic tool calling during live voice & text sessions.
  final bool agentToolsEnabled;

  /// Specific tool IDs disabled by the user.
  final List<String> disabledToolIds;

  /// Per-tool confirmation mode overrides (`true` = Confirms, `false` = Auto).
  final Map<String, bool> toolConfirmationOverrides;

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
    this.hasSeenAgentIntro = true,
    this.agentToolsEnabled = true,
    this.disabledToolIds = const [],
    this.toolConfirmationOverrides = const {},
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
    bool? hasSeenAgentIntro,
    bool? agentToolsEnabled,
    List<String>? disabledToolIds,
    Map<String, bool>? toolConfirmationOverrides,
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
      hasSeenAgentIntro: hasSeenAgentIntro ?? this.hasSeenAgentIntro,
      agentToolsEnabled: agentToolsEnabled ?? this.agentToolsEnabled,
      disabledToolIds: disabledToolIds ?? this.disabledToolIds,
      toolConfirmationOverrides:
          toolConfirmationOverrides ?? this.toolConfirmationOverrides,
    );
  }

  bool get hasApiKey => apiKey != null && apiKey!.isNotEmpty;
}
