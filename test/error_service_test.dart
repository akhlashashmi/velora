import 'package:flutter_test/flutter_test.dart';
import 'package:velora/services/app_logger.dart';
import 'package:velora/services/error_service.dart';

void main() {
  setUp(() {
    AppLogger.clear();
  });

  group('ErrorService', () {
    test('formatAndLogError logs raw technical details to AppLogger and returns friendly message', () {
      const rawException = 'SocketException: Failed host lookup: generativelanguage.googleapis.com (errno = 7)';
      
      final friendly = ErrorService.formatAndLogError(
        rawException,
        source: 'LiveCall',
      );

      // Verify the client message is human-friendly and contains no errno or domain technicalities
      expect(friendly, 'Unable to connect. Please check your internet connection.');
      expect(friendly.contains('errno'), isFalse);
      expect(friendly.contains('googleapis'), isFalse);

      // Verify full technical details are logged to AppLogger
      expect(AppLogger.logs.length, 1);
      expect(AppLogger.logs.first.contains('[LiveCall][ERR]'), isTrue);
      expect(AppLogger.logs.first.contains('Failed host lookup'), isTrue);
    });

    test('toHumanFriendlyMessage maps API key errors correctly', () {
      expect(
        ErrorService.toHumanFriendlyMessage('API key is missing. Please provide your Gemini API key.'),
        'Gemini API key is missing or invalid. Please check Settings.',
      );
      expect(
        ErrorService.toHumanFriendlyMessage('ClientException: API_KEY_INVALID, status: 401'),
        'Invalid Gemini API key. Please check your key in Settings.',
      );
    });

    test('toHumanFriendlyMessage maps rate limits and quotas', () {
      expect(
        ErrorService.toHumanFriendlyMessage('google.rpc.Status: RESOURCE_EXHAUSTED (quota exceeded)'),
        'Gemini API quota exceeded. Check your plan & billing details or switch models in Settings.',
      );
    });

    test('toHumanFriendlyMessage maps microphone permissions and hardware errors', () {
      expect(
        ErrorService.toHumanFriendlyMessage('Microphone permission is required for voice calling.'),
        'Microphone permission is required for voice calling.',
      );
      expect(
        ErrorService.toHumanFriendlyMessage('AudioRecord error: stream busy or failed to initialize'),
        'Microphone is unavailable or being used by another app.',
      );
    });

    test('toHumanFriendlyMessage maps abnormal WebSocket disconnections', () {
      expect(
        ErrorService.toHumanFriendlyMessage('WebSocket closed with code 1006 (Abnormal Closure)'),
        'The conversation was disconnected. Tap the microphone to reconnect.',
      );
    });

    test('toHumanFriendlyMessage provides clean fallback for unexpected exceptions', () {
      expect(
        ErrorService.toHumanFriendlyMessage('SomeUnknownInternalError: NullCheckOperator used on null'),
        'Something went wrong. Please tap to try again.',
      );
    });
  });
}
