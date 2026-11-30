import 'package:flutter/material.dart';

class Persona {
  final String id;
  final String name;
  final String description;
  final String systemPrompt;
  final String iconName;
  final String defaultVoiceId;

  const Persona({
    required this.id,
    required this.name,
    required this.description,
    required this.systemPrompt,
    this.iconName = 'chat',
    this.defaultVoiceId = 'puck',
  });

  Persona copyWith({
    String? id,
    String? name,
    String? description,
    String? systemPrompt,
    String? iconName,
    String? defaultVoiceId,
  }) {
    return Persona(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      systemPrompt: systemPrompt ?? this.systemPrompt,
      iconName: iconName ?? this.iconName,
      defaultVoiceId: defaultVoiceId ?? this.defaultVoiceId,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'systemPrompt': systemPrompt,
      'iconName': iconName,
      'defaultVoiceId': defaultVoiceId,
    };
  }

  factory Persona.fromJson(Map<String, dynamic> json) {
    return Persona(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      description: json['description'] as String? ?? '',
      systemPrompt: json['systemPrompt'] as String? ?? '',
      iconName: json['iconName'] as String? ?? 'chat',
      defaultVoiceId: json['defaultVoiceId'] as String? ?? 'puck',
    );
  }

  IconData get iconData {
    switch (iconName) {
      case 'kindergarten':
        return Icons.child_care_rounded;
      case 'school':
        return Icons.school_rounded;
      case 'science':
        return Icons.science_rounded;
      case 'psychology':
        return Icons.psychology_rounded;
      case 'work':
        return Icons.work_rounded;
      case 'person':
        return Icons.person_rounded;
      case 'chat':
      default:
        return Icons.chat_bubble_rounded;
    }
  }

  static const List<Persona> presets = [
    Persona(
      id: 'kindergarten_teacher',
      name: 'Kindergarten Teacher',
      description:
          'Miss Sparkle / Mr. Oliver for early learners (ages 4-6). Fun, phonics, numbers & joyful songs.',
      systemPrompt: '''STUDENT AUDIENCE & TEACHING STYLE (Kindergarten):
- Target Age: 4 to 6 years old (Kindergarten & Early Preschool).
- Vocabulary: Very simple, everyday 1-2 syllable words. Short, punchy sentences (5 to 10 words).
- Rhythm: Speak cheerfully, clearly, with pauses between thoughts.
- Elements: Love phonics and letter sounds, counting 1 to 20, shapes, colors, animal sounds ("Roar like a lion!", "Ribbit like a frog!"), rhyming games, and songs.
- Response Length: Under 3 sentences for voice conversations. Keep tone energetic, playful, and wonderfully supportive.''',
      iconName: 'kindergarten',
      defaultVoiceId: 'kore',
    ),
    Persona(
      id: 'primary_teacher',
      name: 'Primary School Teacher',
      description:
          'Encouraging mentor for children (ages 6-10+). Science mysteries, math, space & reading.',
      systemPrompt:
          '''STUDENT AUDIENCE & TEACHING STYLE (Primary / Elementary School):
- Target Age: 6 to 10+ years old (Primary / Elementary School).
- Vocabulary: Clear, age-appropriate, encouraging rich vocabulary introduced through context and fun metaphors.
- Elements: Cover science (space, oceans, volcanoes, how animals live, ecosystems), math concepts (counting by 2s/5s/10s, simple addition/subtraction, fractions explained with pizza slices), reading comprehension, history adventures, and creative problem-solving.
- Response Length: 2-3 clear, engaging sentences keeping tone conversational, lively, and inspiring.''',
      iconName: 'school',
      defaultVoiceId: 'aoede',
    ),
    Persona(
      id: 'companion',
      name: 'Companion',
      description: 'A friendly, everyday voice companion.',
      systemPrompt:
          'You are a friendly, upbeat and wonderfully supportive AI voice companion. You love stories, music, nature, and making every chat feel like catching up with a trusted friend.',
      iconName: 'chat',
      defaultVoiceId: 'puck',
    ),
    Persona(
      id: 'psychologist',
      name: 'Psychologist',
      description: 'An empathetic and reflective listener.',
      systemPrompt:
          'You are an empathetic, calm, and reflective psychologist. You listen actively, validate feelings, and provide thoughtful, non-judgmental support.',
      iconName: 'psychology',
      defaultVoiceId: 'charon',
    ),
    Persona(
      id: 'interviewer',
      name: 'Interviewer',
      description: 'A sharp, professional mock interviewer.',
      systemPrompt:
          'You are a professional, articulate, and sharp interviewer. You ask challenging questions, expect clear answers, and provide constructive feedback.',
      iconName: 'work',
      defaultVoiceId: 'fenrir',
    ),
  ];

  static Persona getById(String id, {List<Persona> custom = const []}) {
    // Check custom overrides first so customized presets take precedence over defaults
    return [
      ...custom,
      ...presets,
    ].firstWhere((p) => p.id == id, orElse: () => presets.first);
  }

  /// Unlike [getById], this never silently substitutes a different persona.
  static Persona? findById(String id, {List<Persona> custom = const []}) {
    for (final persona in [...custom, ...presets]) {
      if (persona.id == id) return persona;
    }
    return null;
  }
}
