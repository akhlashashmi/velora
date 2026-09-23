import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import '../models/voice_profile.dart';
import 'app_logger.dart';

/// The structured result produced by the AI Persona Architect.
class GeneratedPersonaResult {
  final String name;
  final String description;
  final String systemPrompt;
  final String recommendedVoiceId;
  final String voiceReasoning;
  final String iconName;

  const GeneratedPersonaResult({
    required this.name,
    required this.description,
    required this.systemPrompt,
    required this.recommendedVoiceId,
    required this.voiceReasoning,
    required this.iconName,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'description': description,
    'systemPrompt': systemPrompt,
    'recommendedVoiceId': recommendedVoiceId,
    'voiceReasoning': voiceReasoning,
    'iconName': iconName,
  };

  factory GeneratedPersonaResult.fromJson(Map<String, dynamic> json) {
    // Validate voice ID against available profiles
    final rawVoiceId = (json['recommendedVoiceId'] as String? ?? '')
        .toLowerCase()
        .trim();
    final allVoices = [
      ...VoiceProfile.femaleVoices,
      ...VoiceProfile.maleVoices,
    ];
    final validVoice = allVoices.any((v) => v.id.toLowerCase() == rawVoiceId)
        ? rawVoiceId
        : 'puck';

    // Validate icon name
    const validIcons = {
      'kindergarten',
      'school',
      'science',
      'psychology',
      'work',
      'person',
      'chat',
    };
    final rawIcon = (json['iconName'] as String? ?? 'chat')
        .toLowerCase()
        .trim();
    final validIcon = validIcons.contains(rawIcon) ? rawIcon : 'chat';

    return GeneratedPersonaResult(
      name: (json['name'] as String? ?? 'Custom Companion').trim(),
      description: (json['description'] as String? ?? '').trim(),
      systemPrompt: (json['systemPrompt'] as String? ?? '').trim(),
      recommendedVoiceId: validVoice,
      voiceReasoning: (json['voiceReasoning'] as String? ?? '').trim(),
      iconName: validIcon,
    );
  }
}

/// Service that leverages Gemini Flash Lite to craft rich, voice-first personas
/// and pair them with the optimal Gemini prebuilt voice and emotional delivery.
class PersonaGeneratorService {
  static const String _logName = 'PersonaGeneratorService';
  static const String _primaryModel = 'gemini-flash-lite-latest';
  static const String _fallbackModel = 'gemini-3.5-flash-lite';

  PersonaGeneratorService._();

  /// Crafts a complete persona and emotional voice match from natural user input.
  static Future<GeneratedPersonaResult> craftPersona({
    required String apiKey,
    required String userInput,
    String? existingDraftName,
    String? existingDraftPrompt,
  }) async {
    final key = apiKey.trim();
    if (key.isEmpty) {
      throw const SocketException(
        'Gemini API key is required to craft personas.',
      );
    }

    final prompt = buildGenerationPrompt(
      userInput: userInput,
      existingDraftName: existingDraftName,
      existingDraftPrompt: existingDraftPrompt,
    );

    AppLogger.log(
      'PersonaGenerator',
      'Invoking Gemini Flash Lite for input: "$userInput"',
    );

    try {
      return await _callGeminiApi(
        apiKey: key,
        model: _primaryModel,
        prompt: prompt,
      );
    } catch (e) {
      developer.log(
        'Failed with $_primaryModel, attempting fallback to $_fallbackModel: $e',
        name: _logName,
      );
      AppLogger.log(
        'PersonaGenerator',
        'Primary model failed ($e). Retrying with $_fallbackModel...',
      );
      return await _callGeminiApi(
        apiKey: key,
        model: _fallbackModel,
        prompt: prompt,
      );
    }
  }

  /// Builds the master prompt with full 30-voice emotional catalog and guidelines.
  static String buildGenerationPrompt({
    required String userInput,
    String? existingDraftName,
    String? existingDraftPrompt,
  }) {
    final buffer = StringBuffer();
    buffer.writeln(
      'You are the Master Persona Architect for Velo AI, a next-generation real-time voice assistant app.',
    );
    buffer.writeln(
      'Your task is to take a user\'s vision and transform it into a deeply immersive, voice-first persona with the ideal Gemini prebuilt voice.',
    );
    buffer.writeln();

    buffer.writeln('=== OFFICIAL GEMINI LIVE PREBUILT VOICES CATALOG ===');
    buffer.writeln('MALE VOICES:');
    for (final v in VoiceProfile.maleVoices) {
      buffer.writeln(
        '- ID: "${v.id}" | Name: ${v.name} | Descriptor: ${v.descriptor} | Perception traits: ${_getAcousticTraits(v.id)}',
      );
    }
    buffer.writeln();
    buffer.writeln('FEMALE VOICES:');
    for (final v in VoiceProfile.femaleVoices) {
      buffer.writeln(
        '- ID: "${v.id}" | Name: ${v.name} | Descriptor: ${v.descriptor} | Perception traits: ${_getAcousticTraits(v.id)}',
      );
    }
    buffer.writeln();

    buffer.writeln('=== AVAILABLE ICON IDENTIFIERS ===');
    buffer.writeln(
      'Choose the most fitting icon from: "kindergarten", "school", "science", "psychology", "work", "person", "chat"',
    );
    buffer.writeln();

    buffer.writeln('=== ARCHITECTURAL GUIDELINES ===');
    buffer.writeln('1. VOICE & EMOTION SYNERGY (CRITICAL):');
    buffer.writeln(
      '   - Select the single best voice from the catalog whose timbre, descriptor, and acoustic energy naturally carry the emotional weight the persona demands.',
    );
    buffer.writeln(
      '   - Explain in "voiceReasoning" (1-2 sentences) why this voice was chosen and how its acoustic color expresses the persona\'s emotional heart.',
    );
    buffer.writeln('2. VOICE-FIRST SYSTEM INSTRUCTION ("systemPrompt"):');
    buffer.writeln(
      '   - Must be crafted specifically for REAL-TIME SPOKEN AUDIO DIALOGUE.',
    );
    buffer.writeln(
      '   - Define clear identity, mannerisms, humor/seriousness, and conversational dynamics.',
    );
    buffer.writeln(
      '   - Include EXPLICIT VOCAL & EMOTION DELIVERY DIRECTIVES: Specify speech tempo, pauses, cadence, warmth or coolness, breathiness, and expressive inflections so the synthetic voice embodies the character\'s emotion.',
    );
    buffer.writeln(
      '   - Keep conversational turns concise (1 to 3 spoken sentences) so users can converse naturally.',
    );
    buffer.writeln(
      '   - STRICT SPOKEN RULES: Never use markdown headers, asterisks (*actions*), bullet lists, code blocks, or emojis. Write solely in natural spoken conversational language.',
    );
    buffer.writeln('3. NAME & DESCRIPTION:');
    buffer.writeln(
      '   - "name": Crisp, evocative name (2-4 words, e.g. "Captain Redbeard", "Dr. Nova Vance", "Zen Master Bodhi").',
    );
    buffer.writeln(
      '   - "description": Catchy 1-sentence summary of role and personality (under 20 words).',
    );
    buffer.writeln();

    buffer.writeln('=== USER INPUT / VISION ===');
    buffer.writeln('User prompt: "${userInput.trim()}"');
    if (existingDraftName != null && existingDraftName.trim().isNotEmpty) {
      buffer.writeln('Existing draft name: "${existingDraftName.trim()}"');
    }
    if (existingDraftPrompt != null && existingDraftPrompt.trim().isNotEmpty) {
      buffer.writeln('Existing draft notes: "${existingDraftPrompt.trim()}"');
    }
    buffer.writeln();

    buffer.writeln('=== OUTPUT FORMAT ===');
    buffer.writeln(
      'Respond ONLY with a valid JSON object matching this schema:',
    );
    buffer.writeln('{');
    buffer.writeln('  "name": "string",');
    buffer.writeln('  "description": "string",');
    buffer.writeln(
      '  "recommendedVoiceId": "string (must match one of the 30 catalog IDs exactly)",',
    );
    buffer.writeln('  "voiceReasoning": "string",');
    buffer.writeln('  "iconName": "string",');
    buffer.writeln('  "systemPrompt": "string"');
    buffer.writeln('}');

    return buffer.toString();
  }

  static String _getAcousticTraits(String id) {
    switch (id) {
      // Male
      case 'puck':
        return 'Playful, upbeat, energetic, cheerful, animated';
      case 'charon':
        return 'Informative, analytical, steady, mature, measured';
      case 'fenrir':
        return 'Excitable, dramatic, dynamic, bold, spirited';
      case 'orus':
        return 'Firm, commanding, authoritative, disciplined, crisp';
      case 'iapetus':
        return 'Clear, articulate, polished, intellectual, objective';
      case 'enceladus':
        return 'Breathy, contemplative, poetic, gentle, reflective';
      case 'umbriel':
        return 'Easy-going, relaxed, mellow, patient, unhurried';
      case 'algieba':
        return 'Smooth, charming, urbane, silky, refined';
      case 'algenib':
        return 'Gravelly, rugged, deep, weathered, gritty, charismatic';
      case 'rasalgethi':
        return 'Informative, scholarly, patient, professorial, didactic';
      case 'schedar':
        return 'Even, balanced, calm, neutral, reliable';
      case 'achird':
        return 'Friendly, approachable, neighborly, earnest, helpful';
      case 'zubenelgenubi':
        return 'Casual, conversational, relaxed, relatable, effortless';
      case 'alnilam':
        return 'Firm, resolute, confident, focused, direct';
      case 'pulcherrima':
        return 'Forward, bold, assertive, daring, modern';
      case 'sadachbia':
        return 'Lively, vibrant, enthusiastic, bright, sparky';
      case 'sadaltager':
        return 'Knowledgeable, seasoned, wise, patient, venerable';

      // Female
      case 'zephyr':
        return 'Bright, airy, uplifting, optimistic, luminous';
      case 'kore':
        return 'Firm, decisive, confident, poised, clear';
      case 'leda':
        return 'Youthful, spirited, enthusiastic, curious, fresh';
      case 'aoede':
        return 'Breezy, whimsical, melodic, cheerful, imaginative';
      case 'callirrhoe':
        return 'Easy-going, soothing, peaceful, harmonious, chill';
      case 'autonoe':
        return 'Bright, radiant, welcoming, expressive, warm';
      case 'despina':
        return 'Smooth, velvety, polished, elegant, articulate';
      case 'erinome':
        return 'Clear, crystalline, sharp, precise, lucid';
      case 'laomedeia':
        return 'Upbeat, joyful, peppy, spirited, motivating';
      case 'achernar':
        return 'Soft, delicate, gentle, whispered, intimate';
      case 'gacrux':
        return 'Mature, grounded, experienced, reassuring, noble';
      case 'vindemiatrix':
        return 'Gentle, compassionate, empathetic, tender, kind';
      case 'sulafat':
        return 'Warm, comforting, deeply empathetic, maternal, nurturing';

      default:
        return 'Balanced, natural, expressive';
    }
  }

  static Future<GeneratedPersonaResult> _callGeminiApi({
    required String apiKey,
    required String model,
    required String prompt,
  }) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 12);

    try {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=${Uri.encodeQueryComponent(apiKey)}',
      );

      final request = await client.postUrl(uri);
      request.headers.contentType = ContentType.json;

      final requestBody = jsonEncode({
        'contents': [
          {
            'parts': [
              {'text': prompt},
            ],
          },
        ],
        'generationConfig': {
          'responseMimeType': 'application/json',
          'responseSchema': {
            'type': 'OBJECT',
            'properties': {
              'name': {'type': 'STRING'},
              'description': {'type': 'STRING'},
              'recommendedVoiceId': {'type': 'STRING'},
              'voiceReasoning': {'type': 'STRING'},
              'iconName': {'type': 'STRING'},
              'systemPrompt': {'type': 'STRING'},
            },
            'required': [
              'name',
              'description',
              'recommendedVoiceId',
              'voiceReasoning',
              'iconName',
              'systemPrompt',
            ],
          },
          'temperature': 0.75,
          'maxOutputTokens': 1000,
        },
      });

      request.write(requestBody);
      final response = await request.close().timeout(
        const Duration(seconds: 14),
      );

      final responseBody = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        final json = jsonDecode(responseBody) as Map<String, dynamic>;
        final candidates = json['candidates'] as List<dynamic>?;
        if (candidates != null && candidates.isNotEmpty) {
          final first = candidates.first as Map<String, dynamic>;
          final content = first['content'] as Map<String, dynamic>?;
          final parts = content?['parts'] as List<dynamic>?;
          if (parts != null && parts.isNotEmpty) {
            final rawText = (parts.first['text'] as String?)?.trim() ?? '';
            final parsedMap = jsonDecode(rawText) as Map<String, dynamic>;
            return GeneratedPersonaResult.fromJson(parsedMap);
          }
        }
        throw const FormatException(
          'No content returned in Gemini candidates.',
        );
      } else {
        String errorMsg = 'HTTP ${response.statusCode}';
        try {
          final errJson = jsonDecode(responseBody) as Map<String, dynamic>;
          final errObj = errJson['error'];
          if (errObj is Map<String, dynamic>) {
            errorMsg = errObj['message']?.toString() ?? errorMsg;
          }
        } catch (_) {}
        throw HttpException('Gemini API Error ($errorMsg)');
      }
    } finally {
      client.close();
    }
  }
}
