import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AssistantStatus {
  const AssistantStatus({
    required this.supported,
    required this.isDefaultAssistant,
    required this.microphoneGranted,
    required this.notificationsEnabled,
    required this.roleSupported,
  });

  const AssistantStatus.unsupported()
    : supported = false,
      isDefaultAssistant = false,
      microphoneGranted = false,
      notificationsEnabled = false,
      roleSupported = false;

  factory AssistantStatus.fromMap(Map<dynamic, dynamic> map) {
    return AssistantStatus(
      supported: map['supported'] as bool? ?? false,
      isDefaultAssistant: map['isDefaultAssistant'] as bool? ?? false,
      microphoneGranted: map['microphoneGranted'] as bool? ?? false,
      notificationsEnabled: map['notificationsEnabled'] as bool? ?? false,
      roleSupported: map['roleSupported'] as bool? ?? false,
    );
  }

  final bool supported;
  final bool isDefaultAssistant;
  final bool microphoneGranted;
  final bool notificationsEnabled;
  final bool roleSupported;

  bool get isReady =>
      supported &&
      isDefaultAssistant &&
      microphoneGranted &&
      notificationsEnabled;
}

class AssistantService {
  static const MethodChannel _channel = MethodChannel(
    'dev.akhlasahmed.velora.flutter/assistant',
  );

  static bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static void setIncomingHandler(
    Future<dynamic> Function(MethodCall call)? handler,
  ) {
    _channel.setMethodCallHandler(handler);
  }

  static Future<void> signalFlutterReady() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('signalFlutterReady');
    } catch (_) {}
  }

  static Future<AssistantStatus> getStatus() async {
    if (!isAndroid) return const AssistantStatus.unsupported();
    try {
      final result = await _channel.invokeMapMethod<dynamic, dynamic>(
        'getAssistantStatus',
      );
      if (result == null) return const AssistantStatus.unsupported();
      return AssistantStatus.fromMap(result);
    } catch (_) {
      return const AssistantStatus.unsupported();
    }
  }

  static Future<bool> requestDefaultAssistant() async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('requestDefaultAssistant') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openAssistantSettings() async {
    if (!isAndroid) return false;
    try {
      final bool? res = await _channel.invokeMethod<bool>(
        'openAssistantSettings',
      );
      return res ?? false;
    } on PlatformException catch (_) {
      return false;
    }
  }

  static Future<bool> requestMicrophonePermission() async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('requestMicrophonePermission') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestNotificationPermission() async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'requestNotificationPermission',
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openAppNotificationSettings() async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'openAppNotificationSettings',
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> startForegroundService({
    required String invocationId,
    required String personaName,
    required String voiceName,
    required bool muted,
  }) async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('startForegroundService', {
            'invocationId': invocationId,
            'personaName': personaName,
            'voiceName': voiceName,
            'muted': muted,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> updateSessionState({
    required String? invocationId,
    required bool active,
    required String callState,
    required bool muted,
    required bool isPlaying,
    required double audioLevel,
    required String personaName,
    required String voiceName,
    required String userCaption,
    required String modelCaption,
    String? error,
    String? actionLabel,
    String? actionType,
    List<Map<String, dynamic>> toolActions = const [],
  }) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('updateSessionState', {
        'invocationId': invocationId,
        'active': active,
        'callState': callState,
        'muted': muted,
        'isPlaying': isPlaying,
        'audioLevel': audioLevel,
        'personaName': personaName,
        'voiceName': voiceName,
        'userCaption': userCaption,
        'modelCaption': modelCaption,
        'error': error,
        'actionLabel': actionLabel,
        'actionType': actionType,
        'toolActions': toolActions,
      });
    } catch (_) {}
  }

  static Future<bool> openMainApp(String route) async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openMainApp', {
            'route': route,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> stopForegroundService() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('stopForegroundService');
    } catch (_) {}
  }
}
