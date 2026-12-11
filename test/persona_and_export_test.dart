import 'package:flutter_test/flutter_test.dart';
import 'package:velora/models/persona.dart';
import 'package:velora/models/session_state.dart';
import 'package:velora/models/voice_profile.dart';
import 'package:velora/services/conversation_export_service.dart';
import 'package:velora/services/persona_builder.dart';

void main() {
  group('Persona & Voice Adoption', () {
    test('Presets have 4 curated personas with distinct default voices', () {
      expect(Persona.presets.length, 4);

      final assistant = Persona.getById('assistant');
      expect(assistant.defaultVoiceId, 'ursa');

      final psychologist = Persona.getById('psychologist');
      expect(psychologist.defaultVoiceId, 'charon');

      final languageCoach = Persona.getById('language_coach');
      expect(languageCoach.defaultVoiceId, 'aoede');

      final interviewer = Persona.getById('interviewer');
      expect(interviewer.defaultVoiceId, 'fenrir');
    });

    test('Custom overrides take precedence over presets in getById', () {
      const editedAssistant = Persona(
        id: 'assistant',
        name: 'Executive Copilot',
        description: 'Customized productivity partner',
        systemPrompt: 'Focus on calendar, priorities, and concise briefs.',
        defaultVoiceId: 'zephyr',
        responseLength: ResponseLength.medium,
      );

      final resolved = Persona.getById(
        'assistant',
        custom: [editedAssistant],
      );

      expect(resolved.name, 'Executive Copilot');
      expect(resolved.defaultVoiceId, 'zephyr');
      expect(resolved.responseLength, ResponseLength.medium);
      expect(resolved.systemPrompt, contains('calendar'));
    });

    test('Persona toJson and fromJson preserves defaultVoiceId and responseLength', () {
      const persona = Persona(
        id: 'custom_123',
        name: 'Astronomy Guide',
        description: 'Teaches telescope astronomy',
        systemPrompt: 'Explore planets and stars.',
        defaultVoiceId: 'iapetus',
        responseLength: ResponseLength.long,
      );

      final json = persona.toJson();
      expect(json['defaultVoiceId'], 'iapetus');
      expect(json['responseLength'], 'long');

      final restored = Persona.fromJson(json);
      expect(restored.id, 'custom_123');
      expect(restored.name, 'Astronomy Guide');
      expect(restored.defaultVoiceId, 'iapetus');
      expect(restored.responseLength, ResponseLength.long);
    });
  });

  group('Persona Isolation & Zero Prompt Leaking', () {
    final puck = VoiceProfile.getById('puck');

    test('Psychologist prompt is strictly therapeutic and has ZERO teacher leaking', () {
      final persona = Persona.getById('psychologist');
      final prompt = PersonaBuilder.buildSystemInstruction(puck, persona, 'English');

      expect(prompt, contains('IDENTITY & COUNSELING APPROACH'));
      expect(prompt, contains('psychologist'));
      expect(prompt, contains('empathetic'));

      expect(prompt, isNot(contains('Miss Sparkle')));
      expect(prompt, isNot(contains('Mr. Oliver')));
      expect(prompt, isNot(contains('I am your teacher')));
    });

    test('Interviewer prompt is strictly professional and has ZERO teacher leaking', () {
      final persona = Persona.getById('interviewer');
      final prompt = PersonaBuilder.buildSystemInstruction(puck, persona, 'English');

      expect(prompt, contains('INTERVIEW RIGOR & OBJECTIVES'));
      expect(prompt, contains('mock interviewer'));
      expect(prompt, contains('hiring interviewer'));

      expect(prompt, isNot(contains('Miss Sparkle')));
      expect(prompt, isNot(contains('Mr. Oliver')));
    });

    test('Custom personas honor responseLength directives', () {
      const shortPersona = Persona(
        id: 'custom_short',
        name: 'Quick Brief',
        description: 'Short answers',
        systemPrompt: 'Be direct.',
        responseLength: ResponseLength.short,
      );
      const mediumPersona = Persona(
        id: 'custom_medium',
        name: 'Balanced Guide',
        description: 'Medium answers',
        systemPrompt: 'Be balanced.',
        responseLength: ResponseLength.medium,
      );
      const longPersona = Persona(
        id: 'custom_long',
        name: 'Deep Explainer',
        description: 'Long answers',
        systemPrompt: 'Go deep.',
        responseLength: ResponseLength.long,
      );

      expect(
        PersonaBuilder.buildSystemInstruction(puck, shortPersona, 'English'),
        contains('1-2 spoken sentences'),
      );
      expect(
        PersonaBuilder.buildSystemInstruction(puck, mediumPersona, 'English'),
        contains('3-5 spoken sentences'),
      );
      expect(
        PersonaBuilder.buildSystemInstruction(puck, longPersona, 'English'),
        contains('thorough, detailed, and rich spoken responses'),
      );
    });

    test('Custom persona adopts exact persona name, forbids voice name, and knows Velora app', () {
      final ursa = VoiceProfile.getById('ursa');
      const atlas = Persona(
        id: 'custom_atlas',
        name: 'Atlas',
        description: 'Calm executive strategist',
        systemPrompt: 'Speak clearly and decisively as Atlas.',
      );

      final prompt = PersonaBuilder.buildSystemInstruction(
        ursa,
        atlas,
        'English',
        runtimeContext: const VeloraRuntimeContext(
          toolsEnabled: true,
          agentMasterEnabled: true,
          enabledToolNames: ['get_current_datetime', 'create_reminder'],
          disabledToolNames: ['set_system_alarm'],
        ),
      );

      expect(prompt, contains('You are Atlas'));
      expect(prompt, contains('inside the Velora app'));
      expect(prompt, contains('NEVER refer to yourself as "Ursa"'));
      expect(prompt, contains('NEVER refer to yourself as "Gemini"'));
      expect(prompt, contains('create_reminder'));
      expect(prompt, contains('AWAITING_CONFIRMATION'));
      expect(prompt, isNot(contains('You are Ursa')));
    });
  });

  group('Markdown Conversation Export', () {
    test('generateMarkdown builds structured markdown with metadata and dialogue turns', () {
      final persona = Persona.getById('language_coach');
      final voice = VoiceProfile.getById('aoede');
      final now = DateTime(2026, 9, 19, 14, 30);

      final transcripts = [
        TranscriptEntry(
          speaker: Speaker.user,
          text: 'How do I order coffee naturally?',
          timestamp: now,
        ),
        TranscriptEntry(
          speaker: Speaker.assistant,
          text: 'You can say: Could I get an iced latte, please?',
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
      expect(md, contains('Active Persona:** Language Coach'));
      expect(md, contains('Voice Profile:** Aoede'));
      expect(md, contains('Total Dialogue Turns:** 2'));
      expect(md, contains('### 👤 You'));
      expect(md, contains('> How do I order coffee naturally?'));
      expect(md, contains('### 🤖 Language Coach (Aoede)'));
      expect(md, contains('> You can say: Could I get an iced latte, please?'));
    });
  });
}
