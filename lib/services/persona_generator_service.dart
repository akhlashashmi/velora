import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import '../models/persona.dart';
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
        : 'ursa';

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
  static const String _fallbackModel = 'gemini-4-hydrogen';
  static const String _decisionModel = 'gemini-decision-1';

  PersonaGeneratorService._();

  /// Crafts a complete persona and emotional voice match from natural user input.
  /// Runs `gemini-decision-1` in parallel for fast closed-set voice & icon
  /// classification, falling back to the text model's choice if needed.
  static Future<GeneratedPersonaResult> craftPersona({
    required String apiKey,
    required String userInput,
    String? existingDraftName,
    String? existingDraftPrompt,
    ResponseLength responseLength = ResponseLength.short,
    bool preferGemini4Voices = true,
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
      responseLength: responseLength,
      preferGemini4Voices: preferGemini4Voices,
    );

    AppLogger.log(
      'PersonaGenerator',
      'Invoking $_primaryModel + $_decisionModel for input: "$userInput" (preferGemini4Voices: $preferGemini4Voices)',
    );

    final decisionFuture = _decideVoiceAndIcon(
      apiKey: key,
      userInput: userInput,
      existingDraftName: existingDraftName,
      existingDraftPrompt: existingDraftPrompt,
      preferGemini4Voices: preferGemini4Voices,
    );

    GeneratedPersonaResult generated;
    try {
      generated = await _callGeminiApi(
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
      generated = await _callGeminiApi(
        apiKey: key,
        model: _fallbackModel,
        prompt: prompt,
      );
    }

    final decision = await decisionFuture;
    if (decision == null) return generated;

    return GeneratedPersonaResult(
      name: generated.name,
      description: generated.description,
      systemPrompt: generated.systemPrompt,
      recommendedVoiceId: decision.voiceId ?? generated.recommendedVoiceId,
      voiceReasoning: generated.voiceReasoning,
      iconName: decision.iconName ?? generated.iconName,
    );
  }

  /// Returns the non-premium voice catalog for persona generation.
  /// When [preferGemini4Voices] is true (Gemini 4 Live active), prioritizes
  /// the new Gemini 4 voices first; when false (Gemini 3.8 Live), returns only
  /// the 30 classic voices compatible with 3.8 Live.
  static List<VoiceProfile> _catalogForGeneration({
    required bool preferGemini4Voices,
  }) {
    if (!preferGemini4Voices) {
      return VoiceProfile.availableForModel(
        'gemini-3.8-live',
        includePremium: false,
      );
    }
    final available = VoiceProfile.availableForModel(
      'gemini-4-live',
      includePremium: false,
    );
    final g4 = available.where((v) => v.requiresGemini4).toList();
    final classic = available.where((v) => !v.requiresGemini4).toList();
    return [...g4, ...classic];
  }

  /// Builds the master prompt with the active model's voice catalog and guidelines.
  static String buildGenerationPrompt({
    required String userInput,
    String? existingDraftName,
    String? existingDraftPrompt,
    ResponseLength responseLength = ResponseLength.short,
    bool preferGemini4Voices = true,
  }) {
    final catalog = _catalogForGeneration(
      preferGemini4Voices: preferGemini4Voices,
    );
    final maleVoices = catalog.where((v) => v.gender == VoiceGender.male);
    final femaleVoices = catalog.where((v) => v.gender == VoiceGender.female);

    final buffer = StringBuffer();
    buffer.writeln(
      'You are the Master Persona Architect for Velora, a next-generation real-time voice assistant app.',
    );
    buffer.writeln(
      'Your task is to take a user\'s vision and transform it into a deeply immersive, voice-first persona with the ideal Gemini prebuilt voice.',
    );
    buffer.writeln();

    buffer.writeln('=== OFFICIAL GEMINI LIVE PREBUILT VOICES CATALOG ===');
    buffer.writeln('MALE VOICES:');
    for (final v in maleVoices) {
      final tierTag = v.requiresGemini4 ? ' [Gemini 4 Live - Priority]' : '';
      buffer.writeln(
        '- ID: "${v.id}" | Name: ${v.name} | Descriptor: ${v.descriptor}$tierTag | Perception traits: ${_getAcousticTraits(v.id)}',
      );
    }
    buffer.writeln();
    buffer.writeln('FEMALE VOICES:');
    for (final v in femaleVoices) {
      final tierTag = v.requiresGemini4 ? ' [Gemini 4 Live - Priority]' : '';
      buffer.writeln(
        '- ID: "${v.id}" | Name: ${v.name} | Descriptor: ${v.descriptor}$tierTag | Perception traits: ${_getAcousticTraits(v.id)}',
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
    if (preferGemini4Voices) {
      buffer.writeln(
        '   - PRIORITIZE voices marked [Gemini 4 Live - Priority] (dipper, pegasus, orbit, orion, ursa, vega, capella, eclipse) by default whenever they fit the persona.',
      );
    }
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
    final lengthDirective = switch (responseLength) {
      ResponseLength.short =>
        'Keep conversational turns short and punchy (1 to 2 spoken sentences) so users can converse rapidly.',
      ResponseLength.medium =>
        'Keep conversational turns balanced and natural (3 to 5 spoken sentences) with helpful context.',
      ResponseLength.long =>
        'Allow thorough, detailed, and expansive spoken responses when the topic calls for depth.',
    };
    buffer.writeln('   - $lengthDirective');
    buffer.writeln(
      '   - STRICT SPOKEN RULES: Never use markdown headers, asterisks (*actions*), bullet lists, code blocks, or emojis. Write solely in natural spoken conversational language.',
    );
    buffer.writeln(
      '   - IDENTITY FIDELITY: Explicitly anchor the persona to the exact "name" field inside the Velora app. NEVER write any Gemini voice catalog name (e.g. Ursa, Puck, Aoede, Charon) as the persona\'s name and NEVER tell the persona to identify as Gemini.',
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
      case 'sadachbia':
        return 'Lively, vibrant, enthusiastic, bright, sparky';
      case 'sadaltager':
        return 'Knowledgeable, seasoned, wise, patient, venerable';

      // Gemini 4 Live Male
      case 'dipper':
        return 'Engaged, deeper, attentive, conversational, grounded';
      case 'pegasus':
        return 'Deep, resonant, confident, steady, warm';
      case 'orbit':
        return 'Energetic, deeper, dynamic, upbeat, modern';
      case 'orion':
        return 'Calm, deeper, bright, composed, reassuring';

      // Female
      case 'pulcherrima':
        return 'Forward, bold, assertive, daring, modern';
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

      // Gemini 4 Live Female
      case 'ursa':
        return 'Balanced, engaged, mid-range, natural, versatile';
      case 'vega':
        return 'Bright, higher-pitched, crisp, upbeat, expressive';
      case 'capella':
        return 'Serene, higher-pitched, British accent, poised, refined';
      case 'eclipse':
        return 'Lively, energetic, mid-range, spirited, expressive';
      case 'flare':
        return 'Warm, expressive, modern, vibrant';
      case 'glow':
        return 'Gentle, soothing, soft, luminous';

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

  static Future<({String? voiceId, String? iconName})?> _decideVoiceAndIcon({
    required String apiKey,
    required String userInput,
    String? existingDraftName,
    String? existingDraftPrompt,
    bool preferGemini4Voices = true,
  }) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 5);
    try {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/decisions?key=${Uri.encodeQueryComponent(apiKey)}',
      );
      final request = await client.postUrl(uri);
      request.headers.contentType = ContentType.json;

      final inputBuffer = StringBuffer(userInput.trim());
      if (existingDraftName != null && existingDraftName.trim().isNotEmpty) {
        inputBuffer.write('\nDraft name: ${existingDraftName.trim()}');
      }
      if (existingDraftPrompt != null &&
          existingDraftPrompt.trim().isNotEmpty) {
        inputBuffer.write('\nDraft notes: ${existingDraftPrompt.trim()}');
      }

      final payload = buildDecisionRequestPayload(
        inputBuffer.toString(),
        preferGemini4Voices: preferGemini4Voices,
      );
      request.write(jsonEncode(payload));
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
      if (response.statusCode != 200) return null;
      final body = await response.transform(utf8.decoder).join();
      return parseDecisionResponse(
        jsonDecode(body) as Map<String, dynamic>,
        preferGemini4Voices: preferGemini4Voices,
      );
    } catch (e) {
      developer.log(
        'Decision model $_decisionModel fallback: $e',
        name: _logName,
      );
      return null;
    } finally {
      client.close();
    }
  }

  /// Builds the `gemini-decision-1` Decisions API payload for voice and icon
  /// classification.
  static Map<String, dynamic> buildDecisionRequestPayload(
    String input, {
    bool preferGemini4Voices = true,
  }) {
    final catalog = _catalogForGeneration(
      preferGemini4Voices: preferGemini4Voices,
    );
    final voiceCriteria = <String, String>{
      for (final v in catalog)
        v.id:
            '${v.gender.name} voice (${v.descriptor}${v.requiresGemini4 ? ", Gemini 4 priority" : ""}): ${_getAcousticTraits(v.id)}',
    };
    return {
      'model': _decisionModel,
      'input': input,
      'questions': {
        'voice': {
          'type': 'choice',
          'instructions': preferGemini4Voices
              ? 'Choose the single best voice ID whose gender, tone, and acoustic traits match this persona. Prioritize Gemini 4 priority voices by default when they fit well.'
              : 'Choose the single best voice ID whose gender, tone, and acoustic traits match this persona.',
          'criteria': voiceCriteria,
        },
        'icon': {
          'type': 'choice',
          'instructions':
              'Choose the single best icon category for this persona.',
          'criteria': {
            'kindergarten': 'Playful, kids, gentle caregiver, or whimsical.',
            'school': 'Teacher, tutor, study coach, or academic mentor.',
            'science': 'Scientist, researcher, engineer, or technical expert.',
            'psychology': 'Therapist, mindfulness, wellness, or empathetic listener.',
            'work': 'Career coach, executive, productivity, or business.',
            'person': 'Character, roleplay, historical figure, or personal friend.',
            'chat': 'General conversational companion or everyday assistant.',
          },
        },
      },
    };
  }

  /// Parses the `answers` map returned by `POST /v1beta/decisions`.
  static ({String? voiceId, String? iconName})? parseDecisionResponse(
    Map<String, dynamic> json, {
    bool preferGemini4Voices = true,
  }) {
    final answers = json['answers'];
    if (answers is! Map<String, dynamic>) return null;

    final voiceChoice = (answers['voice'] as Map<String, dynamic>?)?['choice']
        ?.toString()
        .toLowerCase()
        .trim();
    final iconChoice = (answers['icon'] as Map<String, dynamic>?)?['choice']
        ?.toString()
        .toLowerCase()
        .trim();

    final allowed = _catalogForGeneration(
      preferGemini4Voices: preferGemini4Voices,
    );
    final validVoice =
        voiceChoice != null &&
            allowed.any((v) => v.id.toLowerCase() == voiceChoice)
        ? voiceChoice
        : null;
    const validIcons = {
      'kindergarten',
      'school',
      'science',
      'psychology',
      'work',
      'person',
      'chat',
    };
    final validIcon =
        iconChoice != null && validIcons.contains(iconChoice)
        ? iconChoice
        : null;

    if (validVoice == null && validIcon == null) return null;
    return (voiceId: validVoice, iconName: validIcon);
  }
}
