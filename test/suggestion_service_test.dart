import 'package:flutter_test/flutter_test.dart';
import 'package:velora/models/persona.dart';
import 'package:velora/models/session_state.dart';
import 'package:velora/services/suggestion_service.dart';

void main() {
  group('SuggestionService Tests', () {
    test('getFallbackSuggestions returns kindergarten tailored starters', () {
      final kindergarten = Persona.getById('kindergarten_teacher');
      final suggestions = SuggestionService.getFallbackSuggestions(kindergarten);

      expect(suggestions, isNotEmpty);
      expect(suggestions.length, greaterThanOrEqualTo(3));
      // Should have child-friendly questions
      expect(
        suggestions.any((s) => s.toLowerCase().contains('animal') || s.toLowerCase().contains('story') || s.toLowerCase().contains('color')),
        isTrue,
      );
    });

    test('getFallbackSuggestions returns primary school tailored starters', () {
      final primary = Persona.getById('primary_teacher');
      final suggestions = SuggestionService.getFallbackSuggestions(primary);

      expect(suggestions, isNotEmpty);
      expect(suggestions.length, greaterThanOrEqualTo(3));
      // Should have science / math / history questions
      expect(
        suggestions.any((s) => s.toLowerCase().contains('space') || s.toLowerCase().contains('science') || s.toLowerCase().contains('experiment') || s.toLowerCase().contains('riddle')),
        isTrue,
      );
    });

    test('generateSuggestions falls back gracefully when apiKey is empty', () async {
      final persona = Persona.getById('companion');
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
      final persona = Persona.getById('primary_teacher');
      final transcripts = [
        TranscriptEntry(
          speaker: Speaker.user,
          text: 'Why is the sky blue?',
          timestamp: DateTime.now().subtract(const Duration(seconds: 10)),
        ),
        TranscriptEntry(
          speaker: Speaker.assistant,
          text: 'Because sunlight scatters in the atmosphere, and blue light scatters the most!',
          timestamp: DateTime.now().subtract(const Duration(seconds: 5)),
        ),
      ];

      // With an invalid dummy API key or no network, it must catch the error and return fallback gracefully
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
