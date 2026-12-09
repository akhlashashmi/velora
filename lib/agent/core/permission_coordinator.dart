import 'dart:io';

import 'package:flutter/services.dart';

import 'agent_tool.dart';

/// Runtime readiness status of native Android tool capabilities.
class ToolPermissionStatus {
  final bool supported;
  final bool notificationsGranted;
  final bool exactAlarmsGranted;
  final bool clockAppAvailable;

  const ToolPermissionStatus({
    this.supported = false,
    this.notificationsGranted = false,
    this.exactAlarmsGranted = false,
    this.clockAppAvailable = false,
  });

  bool get remindersReady => notificationsGranted && exactAlarmsGranted;

  factory ToolPermissionStatus.fromMap(Map<dynamic, dynamic> map) {
    return ToolPermissionStatus(
      supported: map['supported'] == true,
      notificationsGranted: map['notificationsGranted'] == true,
      exactAlarmsGranted: map['exactAlarmsGranted'] == true,
      clockAppAvailable: map['clockAppAvailable'] == true,
    );
  }
}

/// Outcome reported by Android when launching `AlarmClock` intents.
class SystemAlarmLaunchResult {
  final bool ok;
  final bool launchedClockUi;
  final bool fallbackNotificationPosted;
  final String? errorCode;
  final String message;

  const SystemAlarmLaunchResult({
    required this.ok,
    this.launchedClockUi = false,
    this.fallbackNotificationPosted = false,
    this.errorCode,
    required this.message,
  });

  factory SystemAlarmLaunchResult.fromMap(Map<dynamic, dynamic> map) {
    return SystemAlarmLaunchResult(
      ok: map['ok'] == true,
      launchedClockUi: map['launchedClockUi'] == true,
      fallbackNotificationPosted: map['fallbackNotificationPosted'] == true,
      errorCode: map['errorCode'] as String?,
      message: (map['message'] as String?) ?? '',
    );
  }
}

/// Testable interface bridging Dart agent tools to native Android capabilities.
abstract class NativeToolBridge {
  bool get isSupported;

  Future<ToolPermissionStatus> getPermissionsStatus();
  Future<bool> requestNotificationPermission();
  Future<bool> requestExactAlarmPermission();

  Future<SystemAlarmLaunchResult> setSystemAlarm({
    required int hour,
    required int minute,
    String? label,
    List<int>? days,
    bool skipUi = false,
  });

  Future<SystemAlarmLaunchResult> openSystemAlarms();

  Future<bool> scheduleReminderAlarm({
    required int reminderId,
    required String title,
    required String notes,
    required int triggerAtMillis,
    required String repeatRule,
  });

  Future<void> cancelReminderAlarm(int reminderId);

  Future<void> syncScheduledReminders(List<Map<String, dynamic>> reminders);
}

class MethodChannelNativeToolBridge implements NativeToolBridge {
  static const MethodChannel _channel = MethodChannel(
    'dev.akhlasahmed.velora.flutter/tools',
  );
  static const MethodChannel _assistantChannel = MethodChannel(
    'dev.akhlasahmed.velora.flutter/assistant',
  );

  @override
  bool get isSupported => Platform.isAndroid;

  @override
  Future<ToolPermissionStatus> getPermissionsStatus() async {
    if (!isSupported) return const ToolPermissionStatus();
    try {
      final map = await _channel.invokeMapMethod<dynamic, dynamic>(
        'getToolPermissionsStatus',
      );
      return map == null
          ? const ToolPermissionStatus()
          : ToolPermissionStatus.fromMap(map);
    } catch (_) {
      return const ToolPermissionStatus();
    }
  }

  @override
  Future<bool> requestNotificationPermission() async {
    if (!isSupported) return false;
    try {
      return await _assistantChannel.invokeMethod<bool>(
            'requestNotificationPermission',
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestExactAlarmPermission() async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('requestExactAlarmPermission') ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<SystemAlarmLaunchResult> setSystemAlarm({
    required int hour,
    required int minute,
    String? label,
    List<int>? days,
    bool skipUi = false,
  }) async {
    if (!isSupported) {
      return const SystemAlarmLaunchResult(
        ok: false,
        errorCode: 'UNSUPPORTED_PLATFORM',
        message: 'System alarms are only supported on Android devices.',
      );
    }
    try {
      final map = await _channel.invokeMapMethod<dynamic, dynamic>(
        'setSystemAlarm',
        <String, dynamic>{
          'hour': hour,
          'minute': minute,
          if (label != null && label.isNotEmpty) 'label': label,
          if (days != null && days.isNotEmpty) 'days': days,
          'skipUi': skipUi,
        },
      );
      if (map == null) {
        return const SystemAlarmLaunchResult(
          ok: false,
          errorCode: 'BRIDGE_ERROR',
          message: 'No response from Android alarm bridge.',
        );
      }
      return SystemAlarmLaunchResult.fromMap(map);
    } on PlatformException catch (e) {
      return SystemAlarmLaunchResult(
        ok: false,
        errorCode: e.code,
        message: e.message ?? 'Could not open system alarm app.',
      );
    }
  }

  @override
  Future<SystemAlarmLaunchResult> openSystemAlarms() async {
    if (!isSupported) {
      return const SystemAlarmLaunchResult(
        ok: false,
        errorCode: 'UNSUPPORTED_PLATFORM',
        message: 'System alarms are only supported on Android devices.',
      );
    }
    try {
      final map = await _channel.invokeMapMethod<dynamic, dynamic>(
        'openSystemAlarms',
      );
      if (map == null) {
        return const SystemAlarmLaunchResult(
          ok: false,
          errorCode: 'BRIDGE_ERROR',
          message: 'No response from Android alarm bridge.',
        );
      }
      return SystemAlarmLaunchResult.fromMap(map);
    } on PlatformException catch (e) {
      return SystemAlarmLaunchResult(
        ok: false,
        errorCode: e.code,
        message: e.message ?? 'Could not open system alarms.',
      );
    }
  }

  @override
  Future<bool> scheduleReminderAlarm({
    required int reminderId,
    required String title,
    required String notes,
    required int triggerAtMillis,
    required String repeatRule,
  }) async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('scheduleReminderAlarm', {
            'id': reminderId,
            'title': title,
            'notes': notes,
            'triggerAtMillis': triggerAtMillis,
            'repeatRule': repeatRule,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> cancelReminderAlarm(int reminderId) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<bool>('cancelReminderAlarm', {
        'id': reminderId,
      });
    } catch (_) {}
  }

  @override
  Future<void> syncScheduledReminders(
    List<Map<String, dynamic>> reminders,
  ) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<bool>('syncScheduledReminders', {
        'reminders': reminders,
      });
    } catch (_) {}
  }
}

/// Evaluates permission prerequisites before executing OS-level tools.
class PermissionCoordinator {
  final NativeToolBridge bridge;

  const PermissionCoordinator(this.bridge);

  Future<ToolPermissionStatus> getStatus() => bridge.getPermissionsStatus();

  Future<bool> requestNotificationPermission() =>
      bridge.requestNotificationPermission();

  Future<bool> requestExactAlarmPermission() =>
      bridge.requestExactAlarmPermission();

  /// Checks [requiredPermissions] and returns `null` when satisfied, or an
  /// actionable [ToolResult] explaining what permission needs user approval.
  Future<ToolResult?> checkPermissions(List<ToolPermission> requiredPermissions) async {
    if (requiredPermissions.isEmpty) return null;
    if (!bridge.isSupported) {
      return ToolResult.error(
        errorCode: 'UNSUPPORTED_PLATFORM',
        message: 'This device feature is only available on Android.',
      );
    }

    final status = await getStatus();
    if (requiredPermissions.contains(ToolPermission.notifications) &&
        !status.notificationsGranted) {
      return ToolResult.error(
        errorCode: 'NOTIFICATION_PERMISSION_REQUIRED',
        requiredActionType: 'notificationPermission',
        requiredActionLabel: 'Allow notifications',
        message:
            'Notification permission is required to alert you when reminders fire.',
        hint:
            'Ask the user to tap Allow notifications so Velora can deliver reminder alerts.',
      );
    }
    if (requiredPermissions.contains(ToolPermission.exactAlarms) &&
        !status.exactAlarmsGranted) {
      return ToolResult.error(
        errorCode: 'EXACT_ALARM_PERMISSION_REQUIRED',
        requiredActionType: 'exactAlarmPermission',
        requiredActionLabel: 'Allow exact alarms',
        message:
            'Alarms & reminders permission is required on Android to trigger reminders at the exact time.',
        hint:
            'Tell the user to tap Allow exact alarms to enable timely reminders in Android settings.',
      );
    }
    if (requiredPermissions.contains(ToolPermission.systemClockApp) &&
        !status.clockAppAvailable) {
      return ToolResult.error(
        errorCode: 'NO_CLOCK_APP',
        message:
            'No compatible Clock/Alarm application was found on this device.',
      );
    }
    return null;
  }
}
