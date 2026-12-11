import 'package:flutter/material.dart';
import 'app_logger.dart';
import '../widgets/app_snackbar.dart';

/// Central service for logging full technical errors while presenting
/// clean, minimal, non-technical messages to the user.
class ErrorService {
  ErrorService._();

  /// Converts any raw technical error/exception into a human-friendly string,
  /// while logging full technical details to [AppLogger] (console & in-app diagnostic logs).
  static String formatAndLogError(
    dynamic error, {
    StackTrace? stackTrace,
    String source = 'App',
  }) {
    final rawError = error?.toString() ?? 'Unknown error';
    
    // 1. Log full technical details to console and in-app log viewer
    final stackStr = stackTrace != null ? '\nStack trace:\n$stackTrace' : '';
    AppLogger.log(source, 'Technical error: $rawError$stackStr', isError: true);

    // 2. Map technical details into clean, client-friendly messages
    return toHumanFriendlyMessage(rawError);
  }

  /// Maps technical jargon, status codes, and exception types to plain English.
  static String toHumanFriendlyMessage(String raw) {
    final lower = raw.toLowerCase();

    // 1. API Key & Authentication issues (high priority)
    if (lower.contains('api_key_invalid') ||
        lower.contains('unauthenticated') ||
        lower.contains('status: 401') ||
        lower.contains('code: 401') ||
        lower.contains('invalid api key')) {
      return 'Invalid Gemini API key. Please check your key in Settings.';
    }
    if (lower.contains('api key') &&
        (lower.contains('missing') ||
            lower.contains('not valid') ||
            lower.contains('invalid') ||
            lower.contains('required') ||
            lower.contains('enter key'))) {
      return 'Gemini API key is missing or invalid. Please check Settings.';
    }

    // 2. Microphone permissions
    if (lower.contains('permission') && lower.contains('microphone')) {
      return 'Microphone permission is required for voice calling.';
    }

    // 3. Rate limits & Quota
    if (lower.contains('resource_exhausted') ||
        lower.contains('rate limit') ||
        lower.contains('quota') ||
        lower.contains('billing') ||
        lower.contains('429')) {
      return 'Gemini API quota exceeded. Check your plan & billing details or switch models in Settings.';
    }

    // 4. Internet connectivity & DNS
    if (lower.contains('failed host lookup') ||
        lower.contains('socketexception') ||
        lower.contains('network is unreachable') ||
        lower.contains('connection refused') ||
        lower.contains('no address associated with hostname') ||
        lower.contains('networkerror') ||
        (lower.contains('clientexception') && lower.contains('socket'))) {
      return 'Unable to connect. Please check your internet connection.';
    }

    // 5. Microphone hardware / stream busy
    if (lower.contains('audiorecord') ||
        lower.contains('mic stream') ||
        lower.contains('recording failed') ||
        lower.contains('record error')) {
      return 'Microphone is unavailable or being used by another app.';
    }

    // WebSocket abnormal closures
    if (lower.contains('1006') ||
        lower.contains('abnormal closure') ||
        lower.contains('broken pipe') ||
        lower.contains('websocketchannel')) {
      return 'The conversation was disconnected. Tap the microphone to reconnect.';
    }

    // Timeouts
    if (lower.contains('timeout') || lower.contains('timed out')) {
      return 'Connection timed out. Please try again.';
    }

    // Server errors
    if (lower.contains('500') || lower.contains('internal error') || lower.contains('server error')) {
      return 'Gemini service is experiencing temporary issues. Please try again shortly.';
    }

    // Generic polite fallback
    return 'Something went wrong. Please tap to try again.';
  }

  /// Convenience helper to log the technical error and display the friendly snackbar.
  static void handleError(
    dynamic error, {
    StackTrace? stackTrace,
    String source = 'App',
    required BuildContext context,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 4),
  }) {
    final friendlyMessage = formatAndLogError(
      error,
      stackTrace: stackTrace,
      source: source,
    );

    AppSnackbar.showError(
      context,
      friendlyMessage,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
    );
  }
}
