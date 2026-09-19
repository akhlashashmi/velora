import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:velora/models/persona.dart';
import 'package:velora/models/session_state.dart';

class SuggestionService {
  static const String _logName = 'SuggestionService';
  static const String _modelName = 'gemini-flash-lite-latest';

  SuggestionService._();

  /// Generates 3-4 context-aware suggestions using `gemini-flash-lite-latest`.
  /// If [transcripts] has messages, uses the latest turns to generate relevant
  /// follow-ups. Otherwise, generates high-quality starters for [persona].
  static Future<List<String>> generateSuggestions({
    required String apiKey,
    required List<TranscriptEntry> transcripts,
    required Persona persona,
    required String language,
  }) async {
    if (apiKey.trim().isEmpty) {
      return getFallbackSuggestions(persona);
    }

    try {
      final prompt = _buildPrompt(transcripts, persona, language);
      final suggestions = await _fetchFromGemini(
        apiKey: apiKey.trim(),
        model: _modelName,
        prompt: prompt,
      );

      if (suggestions.isNotEmpty) {
        return suggestions;
      }
    } catch (e) {
      developer.log(
        'Failed to fetch suggestions from $_modelName: $e',
        name: _logName,
        error: e,
      );
    }

    return getFallbackSuggestions(persona);
  }

  static String _buildPrompt(
    List<TranscriptEntry> transcripts,
    Persona persona,
    String language,
  ) {
    final buffer = StringBuffer();
    buffer.writeln(
      'You are a suggestion generator for a live voice/chat assistant named Velo AI.',
    );
    buffer.writeln('Active Persona: "${persona.name}" - ${persona.description}');
    buffer.writeln('Target Language: $language');
    buffer.writeln();

    if (transcripts.isNotEmpty) {
      buffer.writeln('Recent conversation history:');
      final recent = transcripts.length > 5
          ? transcripts.sublist(transcripts.length - 5)
          : transcripts;

      for (final t in recent) {
        final role = t.speaker == Speaker.user ? 'User' : 'Assistant';
        buffer.writeln('$role: ${t.text.trim()}');
      }
      buffer.writeln();
      buffer.writeln(
        'TASK: Generate exactly 3 to 4 short, highly useful, conversational follow-up questions or replies for the USER to say next.',
      );
      buffer.writeln(
        'GUIDELINES: Keep each suggestion under 8 words. Be natural, contextual, engaging, and in the first person ("I...", "Can you...", "What about..."). Return ONLY a JSON array of strings.',
      );
    } else {
      buffer.writeln(
        'TASK: The conversation has just started. Generate exactly 4 fun, engaging starter questions or prompts that the USER can ask this persona.',
      );
      buffer.writeln(
        'GUIDELINES: Under 8 words each. Tailored to "${persona.name}". Return ONLY a JSON array of strings.',
      );
    }

    return buffer.toString();
  }

  static Future<List<String>> _fetchFromGemini({
    required String apiKey,
    required String model,
    required String prompt,
  }) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 4);

    try {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
      );

      final request = await client.postUrl(uri);
      request.headers.contentType = ContentType.json;

      final requestBody = jsonEncode({
        'contents': [
          {
            'parts': [
              {'text': prompt}
            ]
          }
        ],
        'generationConfig': {
          'responseMimeType': 'application/json',
          'responseSchema': {
            'type': 'ARRAY',
            'items': {'type': 'STRING'}
          },
          'temperature': 0.7,
          'maxOutputTokens': 200,
        }
      });

      request.write(requestBody);
      final response = await request.close().timeout(const Duration(seconds: 4));

      if (response.statusCode == 200) {
        final responseBody = await response.transform(utf8.decoder).join();
        final json = jsonDecode(responseBody) as Map<String, dynamic>;

        final candidates = json['candidates'] as List<dynamic>?;
        if (candidates != null && candidates.isNotEmpty) {
          final first = candidates.first as Map<String, dynamic>;
          final content = first['content'] as Map<String, dynamic>?;
          final parts = content?['parts'] as List<dynamic>?;
          if (parts != null && parts.isNotEmpty) {
            final rawText = (parts.first['text'] as String?)?.trim() ?? '';
            final parsed = jsonDecode(rawText);
            if (parsed is List) {
              return parsed
                  .map((e) => e.toString().trim())
                  .where((e) => e.isNotEmpty)
                  .take(4)
                  .toList();
            }
          }
        }
      } else {
        developer.log(
          'Gemini Flash Lite API error HTTP ${response.statusCode}',
          name: _logName,
        );
      }
    } finally {
      client.close();
    }

    return [];
  }

  /// Persona-tailored fallback suggestions if offline or loading.
  static List<String> getFallbackSuggestions(Persona persona) {
    switch (persona.id) {
      case 'kindergarten_teacher':
        return [
          'Tell me a dinosaur story! 🦕',
          "Let's sing the ABCs! 🎵",
          'What sound does a lion make? 🦁',
          'Can we count to 20? 🔢',
        ];
      case 'primary_teacher':
        return [
          'Why does Saturn have rings? 🪐',
          'Explain black holes! 🌌',
          'How do volcanoes erupt? 🌋',
          'Quiz me on space! 🚀',
        ];
      case 'psychologist':
        return [
          "I've felt stressed lately.",
          'How can I build better habits?',
          'Help me process my day.',
          "Let's talk about mindfulness.",
        ];
      case 'interviewer':
        return [
          "Let's begin the interview!",
          'Ask me a behavioral question.',
          'Give me a problem-solving test.',
          'How did I do on my last answer?',
        ];
      case 'companion':
      default:
        return [
          'Tell me a fun story! 📖',
          'Why is the sky blue? 🌌',
          'Teach me a cool science fact! 🧪',
          "Let's play a word game! 🎮",
        ];
    }
  }
}