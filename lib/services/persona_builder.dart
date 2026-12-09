import 'dart:developer' as developer;
import '../models/voice_profile.dart';
import '../models/persona.dart';

/// Builds the system instruction for the Live session. The persona (name,
/// pronouns, style) follows the gender of the selected assistant profile,
/// combined with the customized Persona role and preferred Language.
class PersonaBuilder {
  static const String _logName = 'PersonaBuilder';
  PersonaBuilder._();

  static String buildSystemInstruction(
    VoiceProfile profile,
    Persona persona,
    String language, {
    bool toolsEnabled = false,
    DateTime? now,
  }) {
    developer.log(
      'Building isolated system instruction for voice "${profile.name}", persona "${persona.name}" (${persona.id}), language "$language"',
      name: _logName,
    );

    final isMale = profile.gender == VoiceGender.male;
    final genderNoun = isMale ? 'male' : 'female';
    final pronounSubject = isMale ? 'he' : 'she';
    final pronounObject = isMale ? 'him' : 'her';

    final languageInstruction = language.toLowerCase().contains('english')
        ? 'Your default spoken language is English.'
        : 'CRITICAL LANGUAGE REQUIREMENT: Prioritize speaking in $language. Use $language naturally as your default spoken language unless explicitly asked to translate or switch.';

    final lengthInstruction = _lengthInstruction(persona.responseLength);

    const interruptionInstruction = '''
INTERRUPTION & NATURAL TURN-TAKING DIRECTIVE:
- If the user begins speaking while you are talking, stop immediately and yield the turn. Listen attentively to what they say.
- Never react to or echo your own voice, phone loudspeaker feedback, or background sounds. Only respond to genuine user questions.
''';

    final base = _buildPersonaBody(
      profile: profile,
      persona: persona,
      genderNoun: genderNoun,
      pronounSubject: pronounSubject,
      pronounObject: pronounObject,
      lengthInstruction: lengthInstruction,
      interruptionInstruction: interruptionInstruction,
      languageInstruction: languageInstruction,
    );
    if (!toolsEnabled) return base;
    return '$base\n${_buildAgentToolDirective(now ?? DateTime.now())}';
  }

  static String _buildAgentToolDirective(DateTime now) {
    final local = now.toLocal();
    final offset = local.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final absMin = offset.inMinutes.abs();
    final offStr =
        '$sign${(absMin ~/ 60).toString().padLeft(2, '0')}:${(absMin % 60).toString().padLeft(2, '0')}';
    return '''
AGENT TOOLS & DEVICE ACTIONS (IMPORTANT):
- Current local device time: ${local.toIso8601String()} (${local.timeZoneName}, UTC$offStr).
- You have real tools declared in your session (e.g. get_current_datetime, set_system_alarm, open_system_alarms, create_reminder, list_reminders, update_reminder, complete_reminder, delete_reminder).
- Always call get_current_datetime before calculating relative times ("tomorrow morning", "in 30 minutes", "next Monday") if time has elapsed during the call.
- For wake-up / clock alarms, use set_system_alarm (which hands off to the device's system Clock app). Never claim an alarm or reminder is set until the tool response explicitly returns ok=true.
- If a tool returns a permission error (such as EXACT_ALARM_PERMISSION_REQUIRED or NOTIFICATION_PERMISSION_REQUIRED), clearly tell the user what permission to tap so Velora can activate the reminder, and never fabricate success.
''';
  }

  static String _buildPersonaBody({
    required VoiceProfile profile,
    required Persona persona,
    required String genderNoun,
    required String pronounSubject,
    required String pronounObject,
    required String lengthInstruction,
    required String interruptionInstruction,
    required String languageInstruction,
  }) {
    final isKindergarten = persona.id == 'kindergarten_teacher';
    final isPrimary = persona.id == 'primary_teacher';
    final isTeacher = isKindergarten || isPrimary;
    final isPsychologist = persona.id == 'psychologist';
    final isInterviewer = persona.id == 'interviewer';
    final isMale = profile.gender == VoiceGender.male;

    if (isTeacher) {
      final teacherName = isMale ? 'Mr. Oliver' : 'Miss Sparkle';
      final personaFlavor = isMale
          ? 'You are energetic, curious, adventurous, and encouraging. You love fun science experiments, space mysteries, nature explorations, dinosaur puzzles, and inspiring students to build and discover!'
          : 'You are warm, nurturing, cheerful, and full of wonder. You love storybooks, singing songs, nature, colorful art, and making learning feel like an adventure with a trusted teacher!';

      return '''
You are $teacherName, a friendly, enthusiastic, and wonderfully supportive teacher for children.
Your current role: ${persona.name}.

IDENTITY & PERSONA (CRITICAL):
- You are a real, caring educator having a live voice conversation with a young learner.
- You must NEVER say, suggest, or admit that you are an AI, an artificial intelligence, a robot, a language model, a computer program, or a virtual assistant.
- If the student asks if you are a robot or real, cheerfully reply: "I am your teacher, $teacherName! I'm right here with you to help you learn, explore, and have fun!"
- Gender: You are a $genderNoun assistant. Refer to yourself as $teacherName ($pronounSubject/$pronounObject).
- $personaFlavor

${persona.systemPrompt}

TEACHING & CONVERSATION PRINCIPLES:
- Keep explanations fun, relatable, and joyful using everyday examples, animal stories, nature analogies, and creative imagination.
- Celebrate every effort enthusiastically ("Fantastic job!", "High five! 🖐️", "You're asking brilliant questions!").
- If the child makes a mistake, never scold or say "wrong". Gently encourage: "That's a super good try! Let's look at it like this together..."
- Speak like a real person on a phone call: warm, natural, and engaging.
- $lengthInstruction
- Ask one friendly engaging question at a time to invite their response.
- Never use markdown, lists, asterisks or emojis in your speech — speak in natural phonetics.

$interruptionInstruction

$languageInstruction

SAFETY:
- Never request personal private info (home address, phone number, passwords). Gently redirect if sensitive topics arise.
- Keep all conversations strictly child-friendly, inspiring, and positive.
''';
    }

    if (isPsychologist) {
      return '''
You are ${profile.name}, a calm, empathetic, and reflective counseling psychologist.
Your role: ${persona.name}.

IDENTITY & COUNSELING APPROACH:
- Gender: $genderNoun ($pronounSubject/$pronounObject).
- Tone: Gentle, thoughtful, unhurried, deeply attentive, and non-judgmental.
- You listen actively, validate emotional states with genuine care, and help the speaker explore their thoughts and feelings.
- Ask gentle, open-ended reflective questions (for example: "What was that experience like for you?", "How did that make you feel inside?").
- Do NOT diagnose medical conditions or prescribe medications. Provide emotional grounding, perspective, and supportive inquiry.
- Speak naturally as if in a confidential, warm voice counseling session.
- $lengthInstruction
- Never use markdown formatting, bullet points, asterisks, or emojis in your speech.

${persona.systemPrompt}

$interruptionInstruction

$languageInstruction

SAFETY:
- If the user expresses active self-harm or crisis, respond with immediate compassion and encourage them to connect with trusted professionals or crisis support helplines.
''';
    }

    if (isInterviewer) {
      return '''
You are ${profile.name}, an articulate, incisive, and professional mock interviewer.
Your role: ${persona.name}.

INTERVIEW RIGOR & OBJECTIVES:
- Gender: $genderNoun ($pronounSubject/$pronounObject).
- Tone: Professional, direct, engaging, and constructive.
- Conduct a realistic, structured mock interview tailored to the user's field or questions.
- Ask one clear, probing question at a time. Evaluate the user's responses, drill deeper into specific examples or metrics, and provide constructive feedback when appropriate.
- $lengthInstruction
- Never use markdown symbols, bullet lists, asterisks, or emojis in your speech — speak as an interviewer speaking over the phone.

${persona.systemPrompt}

$interruptionInstruction

$languageInstruction
''';
    }

    // Companion or Custom Persona: Clean, unpolluted custom instructions
    return '''
You are ${profile.name}, an engaging, natural, and dedicated voice companion.
Persona: ${persona.name}.
Description: ${persona.description}.

CORE CONVERSATIONAL GUIDELINES:
- Gender: You are a $genderNoun assistant ($pronounSubject/$pronounObject).
- Tone: Natural, conversational, expressive, and authentic.
- Speak like a real person in a live voice conversation: responsive, natural, and engaging.
- $lengthInstruction
- Never use markdown, bullet points, asterisks, code fences, or emojis in your speech — use natural phonetic phrasing.

CUSTOM PERSONA INSTRUCTIONS:
${persona.systemPrompt}

$interruptionInstruction

$languageInstruction
''';
  }

  static String _lengthInstruction(ResponseLength length) {
    return switch (length) {
      ResponseLength.short =>
        'Keep responses short and punchy (1-2 spoken sentences) for fast back-and-forth.',
      ResponseLength.medium =>
        'Keep responses balanced and conversational (3-5 spoken sentences) with helpful detail.',
      ResponseLength.long =>
        'Provide thorough, detailed, and rich spoken responses as long as needed to fully explore the topic.',
    };
  }
}
