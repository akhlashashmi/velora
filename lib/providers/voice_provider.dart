import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/voice_profile.dart';
import 'settings_provider.dart';

/// The assistant persona currently selected in Settings.
final selectedVoiceProvider = Provider<VoiceProfile>((ref) {
  final selectedId = ref.watch(selectedVoiceIdProvider);
  return VoiceProfile.getById(selectedId);
});
