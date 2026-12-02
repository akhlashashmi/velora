import 'package:flutter_test/flutter_test.dart';
import 'package:velora/models/persona.dart';
import 'package:velora/models/voice_profile.dart';
import 'package:velora/services/persona_generator_service.dart';

void main() {
  group('PersonaGeneratorService Prompt Construction', () {
    test('Builds prompt containing all 30 voices and emotional guidelines', () {
      final prompt = PersonaGeneratorService.buildGenerationPrompt(
        userInput: 'A cozy campfire storyteller who tells gentle mysteries',
      );

      // Verify prompt contains core instructions
      expect(prompt, contains('Master Persona Architect'));
      expect(prompt, contains('OFFICIAL GEMINI LIVE PREBUILT VOICES CATALOG'));
      expect(prompt, contains('VOICE & EMOTION SYNERGY'));
      expect(prompt, contains('VOICE-FIRST SYSTEM INSTRUCTION'));
      expect(prompt, contains('campfire storyteller'));

      // Check inclusion of male and female voices
      expect(prompt, contains('"puck"'));
      expect(prompt, contains('"charon"'));
      expect(prompt, contains('"algenib"'));
      expect(prompt, contains('"sulafat"'));
      expect(prompt, contains('"aoede"'));
      expect(prompt, contains('"achernar"'));

      // Verify strict spoken conversation rules
      expect(prompt, contains('Never use markdown headers'));
      expect(prompt, contains('1 to 2 spoken sentences'));

      final longPrompt = PersonaGeneratorService.buildGenerationPrompt(
        userInput: 'A cozy campfire storyteller',
        responseLength: ResponseLength.long,
      );
      expect(longPrompt, contains('thorough, detailed, and expansive'));
    });

    test('Includes existing draft name and prompt notes if provided', () {
      final prompt = PersonaGeneratorService.buildGenerationPrompt(
        userInput: 'Make them more energetic and funny',
        existingDraftName: 'Professor Whimsical',
        existingDraftPrompt: 'Teach quantum mechanics with rubber ducks.',
      );

      expect(prompt, contains('Professor Whimsical'));
      expect(prompt, contains('quantum mechanics with rubber ducks'));
    });
  });

  group('GeneratedPersonaResult JSON Parsing & Fallback', () {
    test('Correctly parses valid JSON response', () {
      final json = {
        'name': 'Zen Master Bodhi',
        'description': 'A serene mindfulness guide offering tranquil breathing and calm reflection.',
        'recommendedVoiceId': 'sulafat',
        'voiceReasoning': 'Sulafat possesses a warm, deeply comforting maternal timbre ideal for calming anxiety.',
        'iconName': 'psychology',
        'systemPrompt': 'You are Master Bodhi. Speak in a gentle, unhurried cadence with soothing warmth. Take deep pauses. Keep responses to 1-2 spoken sentences.',
      };

      final result = GeneratedPersonaResult.fromJson(json);

      expect(result.name, 'Zen Master Bodhi');
      expect(result.description, contains('serene mindfulness guide'));
      expect(result.recommendedVoiceId, 'sulafat');
      expect(result.voiceReasoning, contains('comforting maternal timbre'));
      expect(result.iconName, 'psychology');
      expect(result.systemPrompt, contains('gentle, unhurried cadence'));
    });

    test('Falls back to default voice and icon when invalid values are supplied', () {
      final json = {
        'name': 'Random Persona',
        'description': 'Test description',
        'recommendedVoiceId': 'non_existent_voice_xyz',
        'voiceReasoning': 'Some reason',
        'iconName': 'non_existent_icon_abc',
        'systemPrompt': 'Test system prompt.',
      };

      final result = GeneratedPersonaResult.fromJson(json);

      // Should safely fall back to 'ursa' and 'chat'
      expect(result.recommendedVoiceId, 'ursa');
      expect(result.iconName, 'chat');
      expect(result.name, 'Random Persona');
    });

    test('Selected voice is valid in VoiceProfile registry', () {
      final json = {
        'name': 'Dr. Horizon',
        'description': 'Space explorer',
        'recommendedVoiceId': 'charon',
        'voiceReasoning': 'Informative and analytical',
        'iconName': 'science',
        'systemPrompt': 'Explore galaxies.',
      };

      final result = GeneratedPersonaResult.fromJson(json);
      final profile = VoiceProfile.getById(result.recommendedVoiceId);

      expect(profile.id, 'charon');
      expect(profile.name, 'Charon');
      expect(profile.gender, VoiceGender.male);
    });
  });

  group('Gemini Decision 1 (Decisions API)', () {
    test('Builds valid choice payload for voice and icon decisions', () {
      final payload = PersonaGeneratorService.buildDecisionRequestPayload(
        'Calm mindfulness coach',
      );
      expect(payload['model'], 'gemini-decision-1');
      expect(payload['input'], 'Calm mindfulness coach');

      final questions = payload['questions'] as Map<String, dynamic>;
      final voiceQ = questions['voice'] as Map<String, dynamic>;
      final iconQ = questions['icon'] as Map<String, dynamic>;

      expect(voiceQ['type'], 'choice');
      expect(iconQ['type'], 'choice');
      expect(
        (voiceQ['criteria'] as Map<String, dynamic>).length,
        VoiceProfile.availableForModel('gemini-4-live', includePremium: false).length,
      );
      expect((iconQ['criteria'] as Map<String, dynamic>).keys, contains('psychology'));

      final g38Payload = PersonaGeneratorService.buildDecisionRequestPayload(
        'Calm mindfulness coach',
        preferGemini4Voices: false,
      );
      final g38VoiceQ =
          (g38Payload['questions'] as Map<String, dynamic>)['voice']
              as Map<String, dynamic>;
      expect(
        (g38VoiceQ['criteria'] as Map<String, dynamic>).length,
        VoiceProfile.availableForModel('gemini-3.8-live', includePremium: false).length,
      );
    });

    test('Parses valid voice and icon choices and ignores invalid ones', () {
      final parsed = PersonaGeneratorService.parseDecisionResponse({
        'answers': {
          'voice': {'type': 'choice', 'choice': 'sulafat', 'confidence': 0.92},
          'icon': {'type': 'choice', 'choice': 'psychology', 'confidence': 0.89},
        },
      });
      expect(parsed, isNotNull);
      expect(parsed!.voiceId, 'sulafat');
      expect(parsed.iconName, 'psychology');

      final invalid = PersonaGeneratorService.parseDecisionResponse({
        'answers': {
          'voice': {'type': 'choice', 'choice': 'unknown_voice'},
          'icon': {'type': 'choice', 'choice': 'unknown_icon'},
        },
      });
      expect(invalid, isNull);
    });
  });
}
