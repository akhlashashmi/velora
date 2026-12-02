import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velora/models/live_model.dart';
import 'package:velora/models/voice_profile.dart';
import 'package:velora/providers/settings_provider.dart';
import 'package:velora/services/gemini_live_service.dart';
import 'package:velora/services/settings_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('LiveModelOption resolves short and full API IDs', () {
    expect(LiveModelOption.byId('gemini-4-live').apiModelId, 'models/gemini-4-live');
    expect(LiveModelOption.byId('models/gemini-4-live').id, 'gemini-4-live');
    expect(LiveModelOption.byId('gemini-3.8-live').apiModelId, 'models/gemini-3.8-live');
    expect(LiveModelOption.byId('models/gemini-3.8-live').id, 'gemini-3.8-live');
    expect(LiveModelOption.byId('unknown-model').id, LiveModelOption.defaultId);
  });

  test('SettingsNotifier persists selectedModelId', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container.read(settingsProvider.notifier).ready;
    expect(container.read(selectedModelProvider).id, 'gemini-4-live');

    await container.read(settingsProvider.notifier).updateModelId('gemini-3.8-live');
    expect(container.read(selectedModelProvider).id, 'gemini-3.8-live');
    expect(
      container.read(selectedModelProvider).apiModelId,
      'models/gemini-3.8-live',
    );

    final reloaded = await SettingsService().loadSettings();
    expect(reloaded.selectedModelId, 'gemini-3.8-live');
  });

  test('VoiceProfile includes new Gemini 4 Live voices', () {
    for (final id in ['ursa', 'vega', 'capella', 'eclipse', 'dipper', 'orbit']) {
      final voice = VoiceProfile.getById(id);
      expect(voice.id, id);
      expect(voice.requiresGemini4, isTrue);
    }
    expect(VoiceProfile.getById('puck').requiresGemini4, isFalse);
  });

  test('GeminiLiveService defaults to models/gemini-4-live', () {
    final service = GeminiLiveService(apiKey: 'test-key');
    expect(service.modelId, 'models/gemini-4-live');
  });
}
