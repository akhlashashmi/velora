import 'dart:typed_data';

/// Stub implementation for platforms without PCM audio support (e.g., Windows)
class PcmAudioPlayer {
  static Future<void> setup({
    required int sampleRate,
    required int channelCount,
  }) async {
    // Stub: No-op on unsupported platforms
  }

  static void feedPcm(Int16List pcmData) {
    // Stub: No-op on unsupported platforms
  }

  static Future<void> release() async {
    // Stub: No-op on unsupported platforms
  }
}
