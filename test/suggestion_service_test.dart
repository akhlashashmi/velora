import 'package:flutter_test/flutter_test.dart';
import 'package:velora/models/persona.dart';
import 'package:velora/models/session_state.dart';
import 'package:velora/services/suggestion_service.dart';

void main() {
  group('SuggestionService Tests', () {
    test('getFallbackSuggestions returns tailored starters for presets', () {
      final assistant = Persona.getById('assistant');
      final suggestions = SuggestionService.getFallbackSuggestions(assistant);

      expect(suggestions, isNotEmpty);
      expect(suggestions.length, greaterThanOrEqualTo(3));

      final languageCoach = Persona.getById('language_coach');
      final coachSuggestions =
          SuggestionService.getFallbackSuggestions(languageCoach);
      expect(coachSuggestions, isNotEmpty);
      expect(coachSuggestions.length, greaterThanOrEqualTo(3));
    });

    test('generateSuggestions falls back gracefully when apiKey is empty', () async {
      final persona = Persona.getById('assistant');
      final results = await SuggestionService.generateSuggestions(
        apiKey: '',
        transcripts: const [],
        persona: persona,
        language: 'English',
      );

      expect(results, isNotEmpty);
      expect(results, SuggestionService.getFallbackSuggestions(persona));
    });

    test('generateSuggestions handles recent transcripts without crashing when offline', () async {
      final persona = Persona.getById('language_coach');
      final transcripts = [
        TranscriptEntry(
          speaker: Speaker.user,
          text: 'How do I sound more natural in Spanish?',
          timestamp: DateTime.now().subtract(const Duration(seconds: 10)),
        ),
        TranscriptEntry(
          speaker: Speaker.assistant,
          text: 'Try using shorter everyday phrases and listening to the rhythm.',
          timestamp: DateTime.now().subtract(const Duration(seconds: 5)),
        ),
      ];

      final results = await SuggestionService.generateSuggestions(
        apiKey: 'dummy_key',
        transcripts: transcripts,
        persona: persona,
        language: 'English',
      );

      expect(results, isNotEmpty);
      expect(results.length, greaterThanOrEqualTo(3));
    });
  });
}
