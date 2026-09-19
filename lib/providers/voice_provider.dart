import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:velora/models/voice_profile.dart';
import 'package:velora/providers/settings_provider.dart';

/// The assistant persona currently selected in Settings.
final selectedVoiceProvider = Provider<VoiceProfile>((ref) {
  final selectedId = ref.watch(selectedVoiceIdProvider);
  return VoiceProfile.getById(selectedId);
});
