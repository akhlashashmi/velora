import 'package:flutter/material.dart';

enum VoiceGender { male, female }

/// All 30 Gemini Live prebuilt voices, verified against Google's catalog
/// on 2026-11-29 (ai.google.dev/gemini-api/docs/speech-generation#voices).
/// Native-audio Live models accept these via
/// `prebuiltVoiceConfig.voiceName`. [descriptor] is the perception label
/// Google publishes for the voice.
class VoiceProfile {
  final String id;

  /// The actual Gemini voice name sent to the Live API.
  final String name;

  /// Official perception descriptor from the Gemini speech docs.
  final String descriptor;
  final VoiceGender gender;
  final bool requiresGemini4;
  final bool isPremium;

  final Color avatarGradientStart;
  final Color avatarGradientEnd;

  const VoiceProfile({
    required this.id,
    required this.name,
    required this.descriptor,
    required this.gender,
    this.requiresGemini4 = false,
    this.isPremium = false,
    required this.avatarGradientStart,
    required this.avatarGradientEnd,
  });

  String get initials => name.length >= 2
      ? name.substring(0, 2).toUpperCase()
      : name.toUpperCase();

  String get geminiVoiceName => name;

  String get personality => descriptor;

  static const List<VoiceProfile> all = [...maleVoices, ...femaleVoices];

  // Male voices (16 of the 30 official voices).
  static const List<VoiceProfile> maleVoices = [
    VoiceProfile(
      id: 'puck',
      name: 'Puck',
      descriptor: 'Upbeat',
      gender: VoiceGender.male,
      avatarGradientStart: Color(0xFF6C63FF),
      avatarGradientEnd: Color(0xFF3F37C9),
    ),
    VoiceProfile(
      id: 'charon',
      name: 'Charon',
      descriptor: 'Informative',
      gender: VoiceGender.male,
      avatarGradientStart: Color(0xFF4895EF),
      avatarGradientEnd: Color(0xFF3A0CA3),
    ),
    VoiceProfile(
      id: 'fenrir',
      name: 'Fenrir',
      descriptor: 'Excitable',
      gender: VoiceGender.male,
      avatarGradientStart: Color(0xFF7209B7),
      avatarGradientEnd: Color(0xFF560BAD),
    ),
    VoiceProfile(
      id: 'orus',
      name: 'Orus',
      descriptor: 'Firm',
      gender: VoiceGender.male,
      avatarGradientStart: Color(0xFF480CA8),
      avatarGradientEnd: Color(0xFF3A0CA3),
    ),
    VoiceProfile(
      id: 'iapetus',
      name: 'Iapetus',
      descriptor: 'Clear',
      gender: VoiceGender.male,
      avatarGradientStart: Color(0xFF4CC9F0),
      avatarGradientEnd: Color(0xFF4361EE),
    ),
    VoiceProfile(
      id: 'enceladus',
      name: 'Enceladus',
      descriptor: 'Breathy',
      gender: VoiceGender.male,
      avatarGradientStart: Color(0xFF4361EE),
      avatarGradientEnd: Color(0xFF3A0CA3),
    ),
    VoiceProfile(
      id: 'umbriel',
      name: 'Umbriel',
      descriptor: 'Easy-going',
      gender: VoiceGender.male,
      avatarGradientStart: Color(0xFF5A52D5),
      avatarGradientEnd: Color(0xFF3F37C9),
    ),
    VoiceProfile(
      id: 'algieba',
      name: 'Algieba',
      descriptor: 'Smooth',
      gender: VoiceGender.male,
      avatarGradientStart: Color(0xFF7B68EE),
      avatarGradientEnd: Color(0xFF560BAD),
    ),
    VoiceProfile(
      id: 'algenib',
      name: 'Algenib',
      descriptor: 'Gravelly',
      gender: VoiceGender.male,
      avatarGradientStart: Color(0xFF560BAD),
      avatarGradientEnd: Color(0xFF3A0CA3),
    ),
    VoiceProfile(
      id: 'rasalgethi',
      name: 'Rasalgethi',
      descriptor: 'Informative',
      gender: VoiceGender.male,
      avatarGradientStart: Color(0xFF3F37C9),
      avatarGradientEnd: Color(0xFF7209B7),
    ),
    VoiceProfile(
      id: 'schedar',
      name: 'Schedar',
      descriptor: 'Even',
      gender: VoiceGender.male,
      avatarGradientStart: Color(0xFF4CC9F0),
      avatarGradientEnd: Color(0xFF4895EF),
    ),
    VoiceProfile(
      id: 'achird',
      name: 'Achird',
      descriptor: 'Friendly',
      gender: VoiceGender.male,
      avatarGradientStart: Color(0xFF4895EF),
      avatarGradientEnd: Color(0xFF6C63FF),
    ),
    VoiceProfile(
      id: 'zubenelgenubi',
      name: 'Zubenelgenubi',
      descriptor: 'Casual',
      gender: VoiceGender.male,
      avatarGradientStart: Color(0xFF5A52D5),
      avatarGradientEnd: Color(0xFF4361EE),
    ),
    VoiceProfile(
      id: 'alnilam',
      name: 'Alnilam',
      descriptor: 'Firm',
      gender: VoiceGender.male,
      avatarGradientStart: Color(0xFF4895EF),
      avatarGradientEnd: Color(0xFF3F37C9),
    ),
    VoiceProfile(
      id: 'sadachbia',
      name: 'Sadachbia',
      descriptor: 'Lively',
      gender: VoiceGender.male,
      avatarGradientStart: Color(0xFF4CC9F0),
      avatarGradientEnd: Color(0xFF7209B7),
    ),
    VoiceProfile(
      id: 'sadaltager',
      name: 'Sadaltager',
      descriptor: 'Knowledgeable',
      gender: VoiceGender.male,
      avatarGradientStart: Color(0xFF3F37C9),
      avatarGradientEnd: Color(0xFF4895EF),
    ),
    VoiceProfile(
      id: 'dipper',
      name: 'Dipper',
      descriptor: 'Engaged',
      gender: VoiceGender.male,
      requiresGemini4: true,
      avatarGradientStart: Color(0xFF6C63FF),
      avatarGradientEnd: Color(0xFF4895EF),
    ),
    VoiceProfile(
      id: 'pegasus',
      name: 'Pegasus',
      descriptor: 'Deep',
      gender: VoiceGender.male,
      requiresGemini4: true,
      avatarGradientStart: Color(0xFF3A0CA3),
      avatarGradientEnd: Color(0xFF4361EE),
    ),
    VoiceProfile(
      id: 'orbit',
      name: 'Orbit',
      descriptor: 'Energetic',
      gender: VoiceGender.male,
      requiresGemini4: true,
      avatarGradientStart: Color(0xFF4CC9F0),
      avatarGradientEnd: Color(0xFF560BAD),
    ),
    VoiceProfile(
      id: 'orion',
      name: 'Orion',
      descriptor: 'Calm',
      gender: VoiceGender.male,
      requiresGemini4: true,
      avatarGradientStart: Color(0xFF4361EE),
      avatarGradientEnd: Color(0xFF3F37C9),
    ),
  ];

  // Female voices (14 of the 30 official voices).
  static const List<VoiceProfile> femaleVoices = [
    VoiceProfile(
      id: 'zephyr',
      name: 'Zephyr',
      descriptor: 'Bright',
      gender: VoiceGender.female,
      avatarGradientStart: Color(0xFF9D4EDD),
      avatarGradientEnd: Color(0xFF7209B7),
    ),
    VoiceProfile(
      id: 'kore',
      name: 'Kore',
      descriptor: 'Firm',
      gender: VoiceGender.female,
      avatarGradientStart: Color(0xFFE040FB),
      avatarGradientEnd: Color(0xFF9D4EDD),
    ),
    VoiceProfile(
      id: 'leda',
      name: 'Leda',
      descriptor: 'Youthful',
      gender: VoiceGender.female,
      avatarGradientStart: Color(0xFFFF6D00),
      avatarGradientEnd: Color(0xFFE040FB),
    ),
    VoiceProfile(
      id: 'aoede',
      name: 'Aoede',
      descriptor: 'Breezy',
      gender: VoiceGender.female,
      avatarGradientStart: Color(0xFFF72585),
      avatarGradientEnd: Color(0xFFB5179E),
    ),
    VoiceProfile(
      id: 'callirrhoe',
      name: 'Callirrhoe',
      descriptor: 'Easy-going',
      gender: VoiceGender.female,
      avatarGradientStart: Color(0xFFB5179E),
      avatarGradientEnd: Color(0xFF7209B7),
    ),
    VoiceProfile(
      id: 'autonoe',
      name: 'Autonoe',
      descriptor: 'Bright',
      gender: VoiceGender.female,
      avatarGradientStart: Color(0xFF9D4EDD),
      avatarGradientEnd: Color(0xFFE040FB),
    ),
    VoiceProfile(
      id: 'despina',
      name: 'Despina',
      descriptor: 'Smooth',
      gender: VoiceGender.female,
      avatarGradientStart: Color(0xFFE040FB),
      avatarGradientEnd: Color(0xFFF72585),
    ),
    VoiceProfile(
      id: 'erinome',
      name: 'Erinome',
      descriptor: 'Clear',
      gender: VoiceGender.female,
      avatarGradientStart: Color(0xFF7209B7),
      avatarGradientEnd: Color(0xFF9D4EDD),
    ),
    VoiceProfile(
      id: 'laomedeia',
      name: 'Laomedeia',
      descriptor: 'Upbeat',
      gender: VoiceGender.female,
      avatarGradientStart: Color(0xFFFF6D00),
      avatarGradientEnd: Color(0xFFF72585),
    ),
    VoiceProfile(
      id: 'achernar',
      name: 'Achernar',
      descriptor: 'Soft',
      gender: VoiceGender.female,
      avatarGradientStart: Color(0xFF4CC9F0),
      avatarGradientEnd: Color(0xFFE040FB),
    ),
    VoiceProfile(
      id: 'gacrux',
      name: 'Gacrux',
      descriptor: 'Mature',
      gender: VoiceGender.female,
      avatarGradientStart: Color(0xFF9D4EDD),
      avatarGradientEnd: Color(0xFFB5179E),
    ),
    VoiceProfile(
      id: 'vindemiatrix',
      name: 'Vindemiatrix',
      descriptor: 'Gentle',
      gender: VoiceGender.female,
      avatarGradientStart: Color(0xFFF72585),
      avatarGradientEnd: Color(0xFFE040FB),
    ),
    VoiceProfile(
      id: 'sulafat',
      name: 'Sulafat',
      descriptor: 'Warm',
      gender: VoiceGender.female,
      avatarGradientStart: Color(0xFFE040FB),
      avatarGradientEnd: Color(0xFF7209B7),
    ),
    VoiceProfile(
      id: 'pulcherrima',
      name: 'Pulcherrima',
      descriptor: 'Forward',
      gender: VoiceGender.female,
      avatarGradientStart: Color(0xFF7209B7),
      avatarGradientEnd: Color(0xFF3F37C9),
    ),
    VoiceProfile(
      id: 'ursa',
      name: 'Ursa',
      descriptor: 'Balanced',
      gender: VoiceGender.female,
      requiresGemini4: true,
      avatarGradientStart: Color(0xFF9D4EDD),
      avatarGradientEnd: Color(0xFF4361EE),
    ),
    VoiceProfile(
      id: 'vega',
      name: 'Vega',
      descriptor: 'Bright',
      gender: VoiceGender.female,
      requiresGemini4: true,
      avatarGradientStart: Color(0xFFF72585),
      avatarGradientEnd: Color(0xFF7209B7),
    ),
    VoiceProfile(
      id: 'capella',
      name: 'Capella',
      descriptor: 'Serene · British',
      gender: VoiceGender.female,
      requiresGemini4: true,
      avatarGradientStart: Color(0xFF7B68EE),
      avatarGradientEnd: Color(0xFFE040FB),
    ),
    VoiceProfile(
      id: 'eclipse',
      name: 'Eclipse',
      descriptor: 'Lively',
      gender: VoiceGender.female,
      requiresGemini4: true,
      avatarGradientStart: Color(0xFFB5179E),
      avatarGradientEnd: Color(0xFF560BAD),
    ),
    VoiceProfile(
      id: 'flare',
      name: 'Flare',
      descriptor: 'Warm',
      gender: VoiceGender.female,
      requiresGemini4: true,
      isPremium: true,
      avatarGradientStart: Color(0xFFF72585),
      avatarGradientEnd: Color(0xFF4CC9F0),
    ),
    VoiceProfile(
      id: 'glow',
      name: 'Glow',
      descriptor: 'Gentle',
      gender: VoiceGender.female,
      requiresGemini4: true,
      isPremium: true,
      avatarGradientStart: Color(0xFFE040FB),
      avatarGradientEnd: Color(0xFF4895EF),
    ),
  ];

  static List<VoiceProfile> getByGender(VoiceGender gender) {
    return gender == VoiceGender.male ? maleVoices : femaleVoices;
  }

  static List<VoiceProfile> availableForModel(
    String modelId, {
    bool includePremium = true,
  }) {
    final isGemini4 = modelId == 'gemini-4-live' || modelId == 'models/gemini-4-live';
    return all.where((v) {
      if (!isGemini4 && v.requiresGemini4) return false;
      if (!includePremium && v.isPremium) return false;
      return true;
    }).toList();
  }

  static VoiceProfile getById(String id) {
    return all.firstWhere((v) => v.id == id, orElse: () => maleVoices.first);
  }
}
