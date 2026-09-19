import 'dart:async';
import 'package:flutter/foundation.dart';

/// Central logging utility with API-key redaction and live stream for
/// the in-app diagnostic console.
class AppLogger {
  static final StreamController<String> _controller =
      StreamController<String>.broadcast();
  static final List<String> logs = <String>[];

  static final RegExp _keyParam = RegExp(r'key=[^&\s]+');
  static final RegExp _aizaKey = RegExp(r'AIza[0-9A-Za-z_\-]{20,}');

  static Stream<String> get stream => _controller.stream;

  /// Never let an API key reach the logs (URLs in exceptions contain it).
  static String redact(String input) {
    return input
        .replaceAll(_keyParam, 'key=***')
        .replaceAll(_aizaKey, 'AIza***');
  }

  static void log(String tag, String message, {bool isError = false}) {
    final timestamp = DateTime.now().toIso8601String().substring(11, 19);
    final marker = isError ? '[ERR]' : '';
    final entry = '[$timestamp][$tag]$marker ${redact(message)}';
    logs.add(entry);
    if (logs.length > 400) logs.removeAt(0);
    if (!_controller.isClosed) _controller.add(entry);
    debugPrint(entry);
  }

  static void clear() {
    logs.clear();
  }
}
