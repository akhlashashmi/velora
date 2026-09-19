import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

/// Result of a real network round-trip against the Generative Language API.
class ConnectionTestResult {
  final bool ok;
  final String message;

  const ConnectionTestResult(this.ok, this.message);
}

/// Validates a Gemini API key with a real HTTP request to the
/// `v1beta/models` endpoint — the same host the Live WebSocket uses.
class GeminiApiChecker {
  static const String _logName = 'GeminiApiChecker';
  GeminiApiChecker._();

  static const Duration _timeout = Duration(seconds: 15);

  static Future<ConnectionTestResult> testApiKey(String apiKey) async {
    final key = apiKey.trim();
    if (key.isEmpty) {
      developer.log('API key test aborted: key is empty', name: _logName);
      return const ConnectionTestResult(false, 'No API key saved yet.');
    }

    developer.log('Testing API key against generativelanguage.googleapis.com...', name: _logName);

    final client = HttpClient();
    client.connectionTimeout = _timeout;
    try {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models'
        '?pageSize=1&key=${Uri.encodeQueryComponent(key)}',
      );
      final request = await client.getUrl(uri);
      final response = await request
          .close()
          .timeout(_timeout, onTimeout: () => throw TimeoutException('Request timed out'));
      final body = await response.transform(utf8.decoder).join();

      developer.log('API key check returned HTTP status ${response.statusCode}', name: _logName);

      if (response.statusCode == 200) {
        developer.log('API key validation successful', name: _logName);
        return const ConnectionTestResult(
          true,
          'API key is valid — Gemini Live is ready to call.',
        );
      }

      // Try to surface Google's own error message.
      String detail = '';
      try {
        final json = jsonDecode(body) as Map<String, dynamic>;
        final error = json['error'];
        if (error is Map<String, dynamic>) {
          detail = (error['message'] as String?) ?? '';
        }
      } catch (_) {
        // fall through with generic text
      }

      developer.log(
        'API key validation failed (HTTP ${response.statusCode}): $detail',
        name: _logName,
      );

      if (response.statusCode == 400 || response.statusCode == 401) {
        return ConnectionTestResult(
          false,
          detail.isEmpty ? 'API key is not valid.' : detail,
        );
      }
      if (response.statusCode == 403) {
        return ConnectionTestResult(
          false,
          detail.isEmpty
              ? 'Key rejected (403). Enable the Generative Language API for it.'
              : detail,
        );
      }
      return ConnectionTestResult(
        false,
        detail.isEmpty
            ? 'Google returned HTTP ${response.statusCode}.'
            : detail,
      );
    } on TimeoutException catch (e, st) {
      developer.log(
        'API key test timed out',
        name: _logName,
        error: e,
        stackTrace: st,
      );
      return const ConnectionTestResult(
        false,
        'Timed out reaching Google. Check your internet connection.',
      );
    } on SocketException catch (e, st) {
      developer.log(
        'API key test network error: $e',
        name: _logName,
        error: e,
        stackTrace: st,
      );
      return const ConnectionTestResult(
        false,
        'No internet connection.',
      );
    } catch (e, st) {
      developer.log(
        'Unexpected error during API key test: $e',
        name: _logName,
        error: e,
        stackTrace: st,
      );
      return ConnectionTestResult(false, 'Connection test failed: $e');
    } finally {
      client.close();
    }
  }
}
