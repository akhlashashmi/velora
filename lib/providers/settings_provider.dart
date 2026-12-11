import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_settings.dart';
import '../models/live_model.dart';
import '../models/persona.dart';
import '../services/settings_service.dart';

final settingsServiceProvider = Provider<SettingsService>((ref) {
  return SettingsService();
});

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

class SettingsNotifier extends Notifier<AppSettings> {
  late Future<void> ready;

  @override
  AppSettings build() {
    ready = _load();
    return const AppSettings();
  }

  Future<void> _load() async {
    final service = ref.read(settingsServiceProvider);
    final settings = await service.loadSettings();
    if (!ref.mounted) return;
    state = settings;
  }

  Future<void> updateApiKey(String apiKey) async {
    final trimmed = apiKey.trim();
    await ref.read(settingsServiceProvider).saveApiKey(trimmed);
    if (!ref.mounted) return;
    state = state.copyWith(apiKey: trimmed);
  }

  Future<void> updateVoiceId(String voiceId) async {
    await ref.read(settingsServiceProvider).saveVoiceId(voiceId);
    if (!ref.mounted) return;
    state = state.copyWith(selectedVoiceId: voiceId);
  }

  Future<void> updateModelId(String modelId) async {
    final normalized = LiveModelOption.byId(modelId).id;
    await ref.read(settingsServiceProvider).saveModelId(normalized);
    if (!ref.mounted) return;
    state = state.copyWith(selectedModelId: normalized);
  }

  Future<void> updateThemeMode(ThemeMode mode) async {
    await ref.read(settingsServiceProvider).saveThemeMode(mode);
    if (!ref.mounted) return;
    state = state.copyWith(themeMode: mode);
  }

  Future<void> updateLanguage(String language) async {
    await ref.read(settingsServiceProvider).saveLanguage(language);
    if (!ref.mounted) return;
    state = state.copyWith(language: language);
  }

  Future<void> updateSelectedPersonaId(String personaId) async {
    final persona = Persona.getById(personaId, custom: state.customPersonas);
    final voiceId = persona.defaultVoiceId;

    await ref.read(settingsServiceProvider).saveSelectedPersonaId(personaId);
    if (voiceId.isNotEmpty) {
      await ref.read(settingsServiceProvider).saveVoiceId(voiceId);
    }
    if (!ref.mounted) return;
    state = state.copyWith(
      selectedPersonaId: personaId,
      selectedVoiceId: voiceId.isNotEmpty ? voiceId : state.selectedVoiceId,
      clearConversationPersona: true,
    );
  }

  /// Updates the visible persona, voice and language together after history
  /// loading succeeds. A deleted persona remains available only to this chat.
  Future<void> restoreConversationSettings({
    required Persona persona,
    required String voiceId,
    required String language,
  }) async {
    await ready;
    final service = ref.read(settingsServiceProvider);
    final libraryPersona = Persona.findById(
      persona.id,
      custom: state.customPersonas,
    );
    await service.saveSelectedPersonaId(libraryPersona?.id ?? 'assistant');
    await service.saveVoiceId(voiceId);
    await service.saveLanguage(language);
    if (!ref.mounted) return;
    state = state.copyWith(
      selectedPersonaId: persona.id,
      selectedVoiceId: voiceId,
      language: language,
      conversationPersona: persona,
    );
  }

  void releaseConversationPersona() {
    final selected = Persona.findById(
      state.selectedPersonaId,
      custom: state.customPersonas,
    );
    state = state.copyWith(
      selectedPersonaId: selected?.id ?? 'assistant',
      clearConversationPersona: true,
    );
  }

  Future<void> saveOrUpdatePersona(Persona persona) async {
    final list = List<Persona>.from(state.customPersonas);
    final index = list.indexWhere((p) => p.id == persona.id);
    if (index >= 0) {
      list[index] = persona;
    } else {
      list.add(persona);
    }

    await ref.read(settingsServiceProvider).saveCustomPersonas(list);
    await ref.read(settingsServiceProvider).saveSelectedPersonaId(persona.id);
    if (persona.defaultVoiceId.isNotEmpty) {
      await ref
          .read(settingsServiceProvider)
          .saveVoiceId(persona.defaultVoiceId);
    }

    if (!ref.mounted) return;
    state = state.copyWith(
      customPersonas: list,
      selectedPersonaId: persona.id,
      selectedVoiceId: persona.defaultVoiceId.isNotEmpty
          ? persona.defaultVoiceId
          : state.selectedVoiceId,
      clearConversationPersona: true,
    );
  }

  Future<void> resetPresetToDefault(String presetId) async {
    final list = state.customPersonas.where((p) => p.id != presetId).toList();
    await ref.read(settingsServiceProvider).saveCustomPersonas(list);

    final preset = Persona.presets.firstWhere(
      (p) => p.id == presetId,
      orElse: () => Persona.presets.first,
    );

    if (state.selectedPersonaId == presetId) {
      if (preset.defaultVoiceId.isNotEmpty) {
        await ref
            .read(settingsServiceProvider)
            .saveVoiceId(preset.defaultVoiceId);
      }
      if (!ref.mounted) return;
      state = state.copyWith(
        customPersonas: list,
        selectedVoiceId: preset.defaultVoiceId.isNotEmpty
            ? preset.defaultVoiceId
            : state.selectedVoiceId,
        clearConversationPersona: true,
      );
    } else {
      if (!ref.mounted) return;
      state = state.copyWith(customPersonas: list);
    }
  }

  Future<void> addCustomPersona(Persona persona) async {
    await saveOrUpdatePersona(persona);
  }

  Future<void> deleteCustomPersona(String personaId) async {
    final updatedList = state.customPersonas
        .where((p) => p.id != personaId)
        .toList();
    await ref.read(settingsServiceProvider).saveCustomPersonas(updatedList);

    // If we deleted the currently selected one, fallback to default 'companion'
    String newSelectedId = state.selectedPersonaId;
    if (newSelectedId == personaId) {
      newSelectedId = 'assistant';
      await ref
          .read(settingsServiceProvider)
          .saveSelectedPersonaId(newSelectedId);
    }

    if (!ref.mounted) return;
    state = state.copyWith(
      customPersonas: updatedList,
      selectedPersonaId: newSelectedId,
    );
  }

  Future<void> markOnboardingSeen() async {
    final service = ref.read(settingsServiceProvider);
    await service.saveOnboardingSeen(true);
    await service.saveAgentIntroSeen(true);
    if (!ref.mounted) return;
    state = state.copyWith(
      hasSeenOnboarding: true,
      hasSeenAgentIntro: true,
    );
  }

  Future<void> markAgentIntroSeen() async {
    await ref.read(settingsServiceProvider).saveAgentIntroSeen(true);
    if (!ref.mounted) return;
    state = state.copyWith(hasSeenAgentIntro: true);
  }

  Future<void> resetOnboarding() async {
    await ref.read(settingsServiceProvider).saveOnboardingSeen(false);
    if (!ref.mounted) return;
    state = state.copyWith(hasSeenOnboarding: false);
  }

  Future<void> setAgentToolsEnabled(bool enabled) async {
    await ref.read(settingsServiceProvider).saveAgentToolsEnabled(enabled);
    if (!ref.mounted) return;
    state = state.copyWith(agentToolsEnabled: enabled);
  }

  Future<void> setToolEnabled(String toolId, bool enabled) async {
    final updated = List<String>.from(state.disabledToolIds);
    if (enabled) {
      updated.remove(toolId);
    } else if (!updated.contains(toolId)) {
      updated.add(toolId);
    }
    await ref.read(settingsServiceProvider).saveDisabledToolIds(updated);
    if (!ref.mounted) return;
    state = state.copyWith(disabledToolIds: updated);
  }

  Future<void> setToolRequiresConfirmation(
    String toolId,
    bool requiresConfirmation,
  ) async {
    final updated = Map<String, bool>.from(state.toolConfirmationOverrides);
    updated[toolId] = requiresConfirmation;
    await ref
        .read(settingsServiceProvider)
        .saveToolConfirmationOverrides(updated);
    if (!ref.mounted) return;
    state = state.copyWith(toolConfirmationOverrides: updated);
  }
}

// Convenience derived providers.
final apiKeyProvider = Provider<String?>((ref) {
  return ref.watch(settingsProvider).apiKey;
});

final themeModeProvider = Provider<ThemeMode>((ref) {
  return ref.watch(settingsProvider).themeMode;
});

final selectedVoiceIdProvider = Provider<String>((ref) {
  return ref.watch(settingsProvider).selectedVoiceId;
});

final selectedModelProvider = Provider<LiveModelOption>((ref) {
  final id = ref.watch(settingsProvider.select((s) => s.selectedModelId));
  return LiveModelOption.byId(id);
});

final languageProvider = Provider<String>((ref) {
  return ref.watch(settingsProvider).language;
});

final hasSeenOnboardingProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).hasSeenOnboarding;
});

final hasSeenAgentIntroProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider).hasSeenAgentIntro;
});

final agentToolsEnabledProvider = Provider<bool>((ref) {
  return ref.watch(settingsProvider.select((s) => s.agentToolsEnabled));
});

final disabledToolIdsProvider = Provider<Set<String>>((ref) {
  return ref.watch(
    settingsProvider.select((s) => s.disabledToolIds.toSet()),
  );
});

final toolConfirmationOverridesProvider = Provider<Map<String, bool>>((ref) {
  return ref.watch(
    settingsProvider.select((s) => s.toolConfirmationOverrides),
  );
});

final selectedPersonaProvider = Provider<Persona>((ref) {
  final settings = ref.watch(settingsProvider);
  return settings.conversationPersona ??
      Persona.getById(
        settings.selectedPersonaId,
        custom: settings.customPersonas,
      );
});
