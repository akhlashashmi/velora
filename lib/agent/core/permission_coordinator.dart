import 'dart:io';

import 'package:flutter/services.dart';

import 'agent_tool.dart';

/// Runtime readiness status of native Android tool capabilities.
class ToolPermissionStatus {
  final bool supported;
  final bool notificationsGranted;
  final bool exactAlarmsGranted;
  final bool clockAppAvailable;
  final bool contactsGranted;
  final bool whatsappAvailable;

  const ToolPermissionStatus({
    this.supported = false,
    this.notificationsGranted = false,
    this.exactAlarmsGranted = false,
    this.clockAppAvailable = false,
    this.contactsGranted = false,
    this.whatsappAvailable = false,
  });

  bool get remindersReady => notificationsGranted && exactAlarmsGranted;

  factory ToolPermissionStatus.fromMap(Map<dynamic, dynamic> map) {
    return ToolPermissionStatus(
      supported: map['supported'] == true,
      notificationsGranted: map['notificationsGranted'] == true,
      exactAlarmsGranted: map['exactAlarmsGranted'] == true,
      clockAppAvailable: map['clockAppAvailable'] == true,
      contactsGranted: map['contactsGranted'] == true,
      whatsappAvailable: map['whatsappAvailable'] == true,
    );
  }
}

/// Outcome reported by Android when launching Phone, WhatsApp, SMS, or Email intents.
class CommunicationLaunchResult {
  final bool ok;
  final String? errorCode;
  final String message;

  const CommunicationLaunchResult({
    required this.ok,
    this.errorCode,
    required this.message,
  });

  factory CommunicationLaunchResult.fromMap(Map<dynamic, dynamic> map) {
    return CommunicationLaunchResult(
      ok: map['ok'] == true,
      errorCode: map['errorCode'] as String?,
      message: (map['message'] as String?) ?? '',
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
  Future<bool> requestContactsPermission();
  Future<bool> openAppSettings();
  Future<bool> sendTestNotification();
  Future<bool> scheduleTestReminder({int delaySeconds = 10});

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

  Future<List<Map<String, dynamic>>> drainPendingReminderEvents();

  Future<List<Map<String, dynamic>>> searchContacts(
    String query, {
    int limit = 5,
  });

  Future<CommunicationLaunchResult> openDialer(String phoneNumber);

  Future<CommunicationLaunchResult> composeSms({
    required String phoneNumber,
    required String message,
  });

  Future<CommunicationLaunchResult> composeWhatsApp({
    required String phoneNumber,
    required String message,
  });

  Future<CommunicationLaunchResult> composeEmail({
    required String to,
    required String subject,
    required String body,
  });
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
  Future<bool> requestContactsPermission() async {
    if (!isSupported) return false;
    try {
      return await _assistantChannel.invokeMethod<bool>(
            'requestContactsPermission',
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> openAppSettings() async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('openAppSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> sendTestNotification() async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('sendTestNotification') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> scheduleTestReminder({int delaySeconds = 10}) async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('scheduleTestReminder', {
            'delaySeconds': delaySeconds,
          }) ??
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

  @override
  Future<List<Map<String, dynamic>>> drainPendingReminderEvents() async {
    if (!isSupported) return const [];
    try {
      final raw = await _channel.invokeListMethod<dynamic>(
        'drainPendingReminderEvents',
      );
      if (raw == null) return const [];
      return [
        for (final item in raw)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<Map<String, dynamic>>> searchContacts(
    String query, {
    int limit = 5,
  }) async {
    if (!isSupported) return const [];
    try {
      final raw = await _channel.invokeListMethod<dynamic>('searchContacts', {
        'query': query,
        'limit': limit,
      });
      if (raw == null) return const [];
      return [
        for (final item in raw)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<CommunicationLaunchResult> _invokeComm(
    String method,
    Map<String, dynamic> args,
    String fallbackError,
  ) async {
    if (!isSupported) {
      return const CommunicationLaunchResult(
        ok: false,
        errorCode: 'UNSUPPORTED_PLATFORM',
        message: 'This communication action is only supported on Android.',
      );
    }
    try {
      final map = await _channel.invokeMapMethod<dynamic, dynamic>(method, args);
      if (map == null) {
        return CommunicationLaunchResult(
          ok: false,
          errorCode: 'BRIDGE_ERROR',
          message: fallbackError,
        );
      }
      return CommunicationLaunchResult.fromMap(map);
    } on PlatformException catch (e) {
      return CommunicationLaunchResult(
        ok: false,
        errorCode: e.code,
        message: e.message ?? fallbackError,
      );
    }
  }

  @override
  Future<CommunicationLaunchResult> openDialer(String phoneNumber) =>
      _invokeComm(
        'openDialer',
        {'phoneNumber': phoneNumber},
        'Could not open the Phone dialer.',
      );

  @override
  Future<CommunicationLaunchResult> composeSms({
    required String phoneNumber,
    required String message,
  }) => _invokeComm(
    'composeSms',
    {'phoneNumber': phoneNumber, 'message': message},
    'Could not open Messages.',
  );

  @override
  Future<CommunicationLaunchResult> composeWhatsApp({
    required String phoneNumber,
    required String message,
  }) => _invokeComm(
    'composeWhatsApp',
    {'phoneNumber': phoneNumber, 'message': message},
    'Could not open WhatsApp.',
  );

  @override
  Future<CommunicationLaunchResult> composeEmail({
    required String to,
    required String subject,
    required String body,
  }) => _invokeComm(
    'composeEmail',
    {'to': to, 'subject': subject, 'body': body},
    'Could not open your Email app.',
  );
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

  Future<bool> requestContactsPermission() =>
      bridge.requestContactsPermission();

  Future<bool> openAppSettings() => bridge.openAppSettings();

  Future<bool> sendTestNotification() => bridge.sendTestNotification();

  Future<bool> scheduleTestReminder({int delaySeconds = 10}) =>
      bridge.scheduleTestReminder(delaySeconds: delaySeconds);

  /// Checks [requiredPermissions] and returns `null` when satisfied, or an
  /// actionable [ToolResult] explaining what permission needs user approval.
  Future<ToolResult?> checkPermissions(
    List<ToolPermission> requiredPermissions,
  ) async {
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
    if (requiredPermissions.contains(ToolPermission.contacts) &&
        !status.contactsGranted) {
      return ToolResult.error(
        errorCode: 'CONTACTS_PERMISSION_REQUIRED',
        requiredActionType: 'contactsPermission',
        requiredActionLabel: 'Allow contacts',
        message:
            'Contacts permission is required to look up phone numbers or emails by name.',
        hint:
            'Ask the user to tap Allow contacts so Velora can look up the person in their contacts.',
      );
    }
    return null;
  }
}
