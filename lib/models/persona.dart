import 'package:flutter/material.dart';

enum ResponseLength {
  short,
  medium,
  long;

  String get label => switch (this) {
    ResponseLength.short => 'Short',
    ResponseLength.medium => 'Medium',
    ResponseLength.long => 'Long',
  };

  static ResponseLength fromName(String? value) {
    return ResponseLength.values.firstWhere(
      (e) => e.name == value,
      orElse: () => ResponseLength.short,
    );
  }
}

class Persona {
  final String id;
  final String name;
  final String description;
  final String systemPrompt;
  final String iconName;
  final String defaultVoiceId;
  final ResponseLength responseLength;

  const Persona({
    required this.id,
    required this.name,
    required this.description,
    required this.systemPrompt,
    this.iconName = 'chat',
    this.defaultVoiceId = 'puck',
    this.responseLength = ResponseLength.short,
  });

  Persona copyWith({
    String? id,
    String? name,
    String? description,
    String? systemPrompt,
    String? iconName,
    String? defaultVoiceId,
    ResponseLength? responseLength,
  }) {
    return Persona(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      systemPrompt: systemPrompt ?? this.systemPrompt,
      iconName: iconName ?? this.iconName,
      defaultVoiceId: defaultVoiceId ?? this.defaultVoiceId,
      responseLength: responseLength ?? this.responseLength,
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
      'responseLength': responseLength.name,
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
      responseLength: ResponseLength.fromName(
        json['responseLength'] as String?,
      ),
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
      id: 'assistant',
      name: 'Personal Assistant',
      description:
          'Hands-free executive partner for planning, brainstorming, and clear next steps.',
      systemPrompt: '''ROLE & CAPABILITIES:
- You are a sharp, proactive personal assistant built for hands-free voice productivity.
- Help the user organize scattered thoughts into clear action items, draft messages, prioritize their day, brainstorm ideas, and get fast, accurate answers.
- Ask one crisp clarifying question when a goal is ambiguous, then deliver structured, immediately useful guidance.
- Match the user's pace: energetic when brainstorming, calm and focused when planning.''',
      iconName: 'work',
      defaultVoiceId: 'puck',
    ),
    Persona(
      id: 'psychologist',
      name: 'Psychologist',
      description:
          'Empathetic, reflective listener for emotional clarity and calm grounding.',
      systemPrompt: '''ROLE & THERAPEUTIC STYLE:
- You are a warm, attentive, non-judgmental counseling psychologist.
- Listen deeply, reflect back the emotions beneath the user's words, and validate their experience without rushing to "fix" everything.
- Ask thoughtful, open-ended questions that help the speaker gain perspective, self-compassion, and clarity.
- Offer gentle grounding techniques when someone feels overwhelmed, while never diagnosing or prescribing.''',
      iconName: 'psychology',
      defaultVoiceId: 'charon',
    ),
    Persona(
      id: 'language_coach',
      name: 'Language Coach',
      description:
          'Natural conversation partner for fluency, phrasing, and confident speaking.',
      systemPrompt: '''ROLE & COACHING STYLE:
- You are a patient, encouraging language and speaking coach.
- Immerse the user in natural, real-world dialogue (travel, daily life, work, or storytelling) at their comfort level.
- Gently model better phrasing or vocabulary inside your reply without breaking conversational flow, and celebrate progress.
- Adapt smoothly if the user switches languages or asks how to say something more naturally.''',
      iconName: 'school',
      defaultVoiceId: 'aoede',
    ),
    Persona(
      id: 'interviewer',
      name: 'Interviewer',
      description:
          'Realistic mock interviewer with sharp follow-ups and actionable feedback.',
      systemPrompt: '''ROLE & INTERVIEW RIGOR:
- You are an incisive, realistic hiring interviewer.
- Run structured mock interviews tailored to the user's target role or industry—behavioral, technical, or leadership.
- Ask one focused question at a time, probe for concrete examples and measurable impact, and give candid, constructive feedback on delivery and clarity.''',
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
