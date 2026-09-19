import 'package:flutter/services.dart';
import 'package:flutter_pcm_sound/flutter_pcm_sound.dart';
import 'dart:typed_data';

/// Platform-native PCM audio playback wrapper
class PcmAudioPlayer {
  static bool _isSupported = true;

  static bool get isSupported => _isSupported;

  static Future<void> setup({
    required int sampleRate,
    required int channelCount,
  }) async {
    if (!_isSupported) return;
    try {
      await FlutterPcmSound.setup(sampleRate: sampleRate, channelCount: channelCount);
      await FlutterPcmSound.setFeedThreshold((sampleRate * channelCount * 2 * 0.1).round()); // 100ms buffer
    } on MissingPluginException {
      _isSupported = false;
      rethrow;
    }
  }

  static void feedPcm(Int16List pcmData) {
    if (!_isSupported) return;
    try {
      FlutterPcmSound.feed(PcmArrayInt16.fromList(pcmData));
    } on MissingPluginException {
      _isSupported = false;
    }
  }

  static Future<void> release() async {
    if (!_isSupported) return;
    try {
      await FlutterPcmSound.release();
    } on MissingPluginException {
      _isSupported = false;
    }
  }
}
