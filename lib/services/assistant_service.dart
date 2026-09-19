import 'package:flutter/services.dart';

class AssistantService {
  static const MethodChannel _channel =
      MethodChannel('dev.akhlasahmed.velora.flutter/assistant');

  static Future<bool> openAssistantSettings() async {
    try {
      final bool? res = await _channel.invokeMethod<bool>('openAssistantSettings');
      return res ?? false;
    } on PlatformException catch (_) {
      return false;
    }
  }
}
