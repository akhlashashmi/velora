import 'package:flutter_test/flutter_test.dart';
import 'package:velora/models/persona.dart';
import 'package:velora/models/session_state.dart';
import 'package:velora/models/voice_profile.dart';
import 'package:velora/services/conversation_export_service.dart';
import 'package:velora/services/persona_builder.dart';

void main() {
  group('Persona & Voice Adoption', () {
    test('Presets have distinct adopted default voices', () {
      final kindergarten = Persona.getById('kindergarten_teacher');
      expect(kindergarten.defaultVoiceId, 'kore');

      final primary = Persona.getById('primary_teacher');
      expect(primary.defaultVoiceId, 'aoede');

      final companion = Persona.getById('companion');
      expect(companion.defaultVoiceId, 'puck');

      final psychologist = Persona.getById('psychologist');
      expect(psychologist.defaultVoiceId, 'charon');

      final interviewer = Persona.getById('interviewer');
      expect(interviewer.defaultVoiceId, 'fenrir');
    });

    test('Custom overrides take precedence over presets in getById', () {
      const editedKindergarten = Persona(
        id: 'kindergarten_teacher',
        name: 'Super Teacher',
        description: 'Customized early learning instructor',
        systemPrompt: 'You are Super Teacher. Focus on geometry and colors.',
        defaultVoiceId: 'zephyr',
      );

      final resolved = Persona.getById(
        'kindergarten_teacher',
        custom: [editedKindergarten],
      );

      expect(resolved.name, 'Super Teacher');
      expect(resolved.defaultVoiceId, 'zephyr');
      expect(resolved.systemPrompt, contains('Super Teacher'));
    });

    test('Persona toJson and fromJson preserves defaultVoiceId', () {
      const persona = Persona(
        id: 'custom_123',
        name: 'Astronomy Guide',
        description: 'Teaches telescope astronomy',
        systemPrompt: 'Explore planets and stars.',
        defaultVoiceId: 'iapetus',
      );

      final json = persona.toJson();
      expect(json['defaultVoiceId'], 'iapetus');

      final restored = Persona.fromJson(json);
      expect(restored.id, 'custom_123');
      expect(restored.name, 'Astronomy Guide');
      expect(restored.defaultVoiceId, 'iapetus');
    });
  });

  group('Persona Isolation & Zero Prompt Leaking', () {
    final puck = VoiceProfile.getById('puck');
    final kore = VoiceProfile.getById('kore');

    test('Kindergarten teacher includes teacher persona and child guidance', () {
      final persona = Persona.getById('kindergarten_teacher');
      final prompt = PersonaBuilder.buildSystemInstruction(kore, persona, 'English');

      expect(prompt, contains('Miss Sparkle'));
      expect(prompt, contains('TEACHING & CONVERSATION PRINCIPLES'));
      expect(prompt, contains('animal stories'));
      expect(prompt, contains('High five!'));
    });

    test('Psychologist prompt is strictly therapeutic and has ZERO teacher leaking', () {
      final persona = Persona.getById('psychologist');
      final prompt = PersonaBuilder.buildSystemInstruction(puck, persona, 'English');

      expect(prompt, contains('IDENTITY & COUNSELING APPROACH'));
      expect(prompt, contains('psychologist'));
      expect(prompt, contains('empathetic'));

      // Strict check: zero teacher / child education leaking
      expect(prompt, isNot(contains('Miss Sparkle')));
      expect(prompt, isNot(contains('Mr. Oliver')));
      expect(prompt, isNot(contains('I am your teacher')));
      expect(prompt, isNot(contains('dinosaur puzzles')));
      expect(prompt, isNot(contains('animal stories')));
      expect(prompt, isNot(contains('High five!')));
      expect(prompt, isNot(contains('phonics')));
    });

    test('Interviewer prompt is strictly professional and has ZERO teacher leaking', () {
      final persona = Persona.getById('interviewer');
      final prompt = PersonaBuilder.buildSystemInstruction(puck, persona, 'English');

      expect(prompt, contains('INTERVIEW RIGOR & OBJECTIVES'));
      expect(prompt, contains('mock interviewer'));
      expect(prompt, contains('interviewee'));

      // Strict check: zero teacher / child education leaking
      expect(prompt, isNot(contains('Miss Sparkle')));
      expect(prompt, isNot(contains('Mr. Oliver')));
      expect(prompt, isNot(contains('I am your teacher')));
      expect(prompt, isNot(contains('dinosaur puzzles')));
      expect(prompt, isNot(contains('animal stories')));
      expect(prompt, isNot(contains('child-friendly')));
    });

    test('Companion & Custom personas honor custom instructions cleanly', () {
      const customPersona = Persona(
        id: 'custom_writer',
        name: 'Novel Editor',
        description: 'Helps outline sci-fi novels',
        systemPrompt: 'Focus strictly on narrative arcs, plot twists, and pacing.',
        defaultVoiceId: 'charon',
      );

      final prompt = PersonaBuilder.buildSystemInstruction(puck, customPersona, 'English');

      expect(prompt, contains('CORE CONVERSATIONAL GUIDELINES'));
      expect(prompt, contains('Novel Editor'));
      expect(prompt, contains('Focus strictly on narrative arcs, plot twists, and pacing.'));

      // Zero leaking
      expect(prompt, isNot(contains('Miss Sparkle')));
      expect(prompt, isNot(contains('Mr. Oliver')));
      expect(prompt, isNot(contains('teacher')));
      expect(prompt, isNot(contains('dinosaur puzzles')));
    });
  });

  group('Markdown Conversation Export', () {
    test('generateMarkdown builds structured markdown with metadata and dialogue turns', () {
      final persona = Persona.getById('primary_teacher');
      final voice = VoiceProfile.getById('aoede');
      final now = DateTime(2026, 9, 19, 14, 30);

      final transcripts = [
        TranscriptEntry(
          speaker: Speaker.user,
          text: 'Why does Saturn have rings?',
          timestamp: now,
        ),
        TranscriptEntry(
          speaker: Speaker.assistant,
          text: 'Saturn has rings made of billions of pieces of ice and rock orbiting the planet!',
          timestamp: now.add(const Duration(seconds: 4)),
        ),
      ];

      final md = ConversationExportService.generateMarkdown(
        transcripts: transcripts,
        persona: persona,
        voice: voice,
        language: 'English (US)',
        startedAt: now,
      );

      expect(md, contains('# 🎙️ Velora — Conversation Transcript'));
      expect(md, contains('Active Persona:** Primary School Teacher'));
      expect(md, contains('Voice Profile:** Aoede'));
      expect(md, contains('Total Dialogue Turns:** 2'));
      expect(md, contains('### 👤 You'));
      expect(md, contains('> Why does Saturn have rings?'));
      expect(md, contains('### 🤖 Primary School Teacher (Miss Sparkle)'));
      expect(md, contains('> Saturn has rings made of billions of pieces of ice and rock'));
    });
  });
}
