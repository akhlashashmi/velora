import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:velora/models/persona.dart';
import 'package:velora/models/session_state.dart';
import 'package:velora/models/voice_profile.dart';

class ExportResult {
  final bool success;
  final String? filePath;
  final String? error;
  final int turnCount;

  const ExportResult({
    required this.success,
    this.filePath,
    this.error,
    this.turnCount = 0,
  });
}

class ConversationExportService {
  ConversationExportService._();

  static String generateMarkdown({
    required List<TranscriptEntry> transcripts,
    required Persona persona,
    required VoiceProfile voice,
    required String language,
    DateTime? startedAt,
  }) {
    final now = DateTime.now();
    final startTime = startedAt ??
        (transcripts.isNotEmpty ? transcripts.first.timestamp : now);
    final duration = now.difference(startTime);
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    final durationStr = '${minutes}m ${seconds}s';

    final buffer = StringBuffer();
    buffer.writeln('# 🎙️ Velo AI — Conversation Transcript');
    buffer.writeln();
    buffer.writeln('> **Session Metadata**');
    buffer.writeln('> - **Date & Time:** ${_formatTimestamp(startTime)}');
    buffer.writeln('> - **Active Persona:** ${persona.name}');
    buffer.writeln('> - **Role Description:** ${persona.description}');
    buffer.writeln(
        '> - **Voice Profile:** ${voice.name} (${voice.descriptor}, ${voice.gender.name})');
    buffer.writeln('> - **Language:** $language');
    buffer.writeln('> - **Total Dialogue Turns:** ${transcripts.length}');
    buffer.writeln('> - **Duration:** $durationStr');
    buffer.writeln();
    buffer.writeln('---');
    buffer.writeln();
    buffer.writeln('## 💬 Dialogue Transcript');
    buffer.writeln();

    if (transcripts.isEmpty) {
      buffer.writeln('*No conversation entries were recorded in this session.*');
      return buffer.toString();
    }

    final isTeacher =
        persona.id == 'kindergarten_teacher' || persona.id == 'primary_teacher';
    final isMale = voice.gender == VoiceGender.male;
    final assistantDisplayName = isTeacher
        ? (isMale
            ? '${persona.name} (Mr. Oliver)'
            : '${persona.name} (Miss Sparkle)')
        : '${persona.name} (${voice.name})';

    for (int i = 0; i < transcripts.length; i++) {
      final entry = transcripts[i];
      final isUser = entry.speaker == Speaker.user;
      final speakerLabel = isUser ? '👤 You' : '🤖 $assistantDisplayName';
      final timeStr = _formatTime(entry.timestamp);

      buffer.writeln('### $speakerLabel');
      buffer.writeln('*$timeStr*');
      buffer.writeln();
      buffer.writeln('> ${entry.text.trim().replaceAll('\n', '\n> ')}');
      buffer.writeln();
    }

    buffer.writeln('---');
    buffer.writeln('*Exported from Velo AI — Powered by Gemini 3.8 Live API*');

    return buffer.toString();
  }

  static Future<ExportResult> exportConversation({
    required List<TranscriptEntry> transcripts,
    required Persona persona,
    required VoiceProfile voice,
    required String language,
    DateTime? startedAt,
  }) async {
    if (transcripts.isEmpty) {
      return const ExportResult(
        success: false,
        error: 'No conversation messages to export.',
      );
    }

    try {
      final markdown = generateMarkdown(
        transcripts: transcripts,
        persona: persona,
        voice: voice,
        language: language,
        startedAt: startedAt,
      );

      // Copy to system clipboard
      await Clipboard.setData(ClipboardData(text: markdown));

      // Resolve downloads directory
      final dirPath = await _resolveDownloadDirectory();
      final safePersonaName = persona.name
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final timestampStr = DateTime.now().millisecondsSinceEpoch;
      final fileName = 'velo_conversation_${safePersonaName}_$timestampStr.md';
      final file = File('$dirPath/$fileName');

      await file.writeAsString(markdown);

      return ExportResult(
        success: true,
        filePath: file.path,
        turnCount: transcripts.length,
      );
    } catch (e) {
      return ExportResult(
        success: false,
        error: 'Failed to export conversation: $e',
      );
    }
  }

  static Future<String> _resolveDownloadDirectory() async {
    try {
      if (Platform.isWindows) {
        final userProfile = Platform.environment['USERPROFILE'];
        if (userProfile != null) {
          final winDownloads = Directory('$userProfile\\Downloads');
          if (await winDownloads.exists()) {
            return winDownloads.path;
          }
        }
      } else if (Platform.isAndroid) {
        final androidDownloads = Directory('/storage/emulated/0/Download');
        if (await androidDownloads.exists()) {
          return androidDownloads.path;
        }
        final external = await getExternalStorageDirectory();
        if (external != null) return external.path;
      }

      final downloads = await getDownloadsDirectory();
      if (downloads != null) {
        return downloads.path;
      }

      final appDocs = await getApplicationDocumentsDirectory();
      return appDocs.path;
    } catch (_) {
      final appDocs = await getApplicationDocumentsDirectory();
      return appDocs.path;
    }
  }

  static String _formatTimestamp(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$y-$m-$d $h:$min:$s';
  }

  static String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$min:$s';
  }
}