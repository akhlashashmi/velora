import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:velora/models/session_state.dart';
import 'package:velora/providers/session_provider.dart';
import 'package:velora/services/app_logger.dart';
import 'package:velora/theme/app_colors.dart';

class LogsScreen extends ConsumerStatefulWidget {
  const LogsScreen({super.key});

  @override
  ConsumerState<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends ConsumerState<LogsScreen> {
  final ScrollController _scrollController = ScrollController();
  bool _autoScroll = true;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final notifier = ref.read(sessionProvider.notifier);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final bool healthy =
        session.callState == LiveCallState.listening ||
        session.callState == LiveCallState.speaking;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF070912) : AppColors.lightBackground,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back,
            color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
          ),
          onPressed: () => context.pop(),
        ),
        title: Text(
          'Diagnostic Logs',
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.w600,
            fontSize: 18,
            color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.copy_rounded, size: 20),
            tooltip: 'Copy all logs',
            color: const Color(0xFF94A3B8),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: AppLogger.logs.join('\n')));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('All logs copied to clipboard')),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded, size: 22),
            tooltip: 'Clear logs',
            color: const Color(0xFF94A3B8),
            onPressed: () {
              AppLogger.clear();
              setState(() {});
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Logs cleared')),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, size: 22),
            tooltip: 'Reconnect Call',
            color: const Color(0xFF818CF8),
            onPressed: () async {
              await notifier.endCall();
              await notifier.startCall();
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: StreamBuilder<String>(
        stream: AppLogger.stream,
        builder: (context, snapshot) {
          final currentLogs = AppLogger.logs;

          return Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Live Session Status Badges
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _buildBadge('Model', 'gemini-3.8-live', Colors.cyanAccent),
                    _buildBadge(
                      'State',
                      session.callState.name,
                      healthy ? Colors.green : Colors.orange,
                    ),
                    _buildBadge(
                      'Handshake',
                      healthy ? 'Complete' : 'Pending',
                      session.isSessionActive ? Colors.green : Colors.red,
                    ),
                    _buildBadge(
                      'Sent',
                      '${(session.audioBytesSent / 1024).toStringAsFixed(1)} KB',
                      Colors.blue,
                    ),
                    _buildBadge(
                      'Received',
                      '${(session.audioBytesReceived / 1024).toStringAsFixed(1)} KB',
                      Colors.purple,
                    ),
                    _buildBadge(
                      'Mic',
                      session.muted
                          ? 'muted'
                          : (session.isPlaying
                              ? 'paused (Gemini speaking)'
                              : 'open'),
                      session.muted
                          ? Colors.redAccent
                          : (session.isPlaying ? Colors.orange : Colors.green),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Interruption Switch
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F1424),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF1E2640)),
                  ),
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                      'Allow interrupting Gemini (half-duplex bypass)',
                      style: TextStyle(fontSize: 13, color: Colors.white, fontWeight: FontWeight.w500),
                    ),
                    subtitle: const Text(
                      'Off = mic gates while Gemini speaks to prevent room echo.',
                      style: TextStyle(fontSize: 11, color: Colors.white54),
                    ),
                    value: session.allowInterrupt,
                    onChanged: notifier.setAllowInterrupt,
                  ),
                ),
                const SizedBox(height: 10),

                // Test Actions
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF1E3A8A),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          minimumSize: const Size.fromHeight(38),
                        ),
                        icon: const Icon(Icons.chat_bubble_outline_rounded, size: 16),
                        label: const Text('Test prompt', style: TextStyle(fontSize: 13)),
                        onPressed: () {
                          notifier.sendText('Hello! Introduce yourself briefly in one sentence.');
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF14532D),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          minimumSize: const Size.fromHeight(38),
                        ),
                        icon: const Icon(Icons.check_circle_outline_rounded, size: 16),
                        label: const Text('Done speaking', style: TextStyle(fontSize: 13)),
                        onPressed: notifier.sendDoneSpeaking,
                      ),
                    ),
                  ],
                ),

                if (session.error != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.redAccent.withValues(alpha: 0.5)),
                    ),
                    child: Text(
                      'Session Error: ${session.error}',
                      style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                    ),
                  ),
                ],

                const SizedBox(height: 14),

                // Terminal Title and Autoscroll indicator
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Realtime Event Log (${currentLogs.length} entries)',
                      style: GoogleFonts.inter(
                        color: const Color(0xFF94A3B8),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    GestureDetector(
                      onTap: () => setState(() => _autoScroll = !_autoScroll),
                      child: Row(
                        children: [
                          Icon(
                            _autoScroll ? Icons.lock_clock_rounded : Icons.lock_open_rounded,
                            size: 14,
                            color: _autoScroll ? const Color(0xFF818CF8) : Colors.grey,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _autoScroll ? 'Auto-scroll on' : 'Auto-scroll off',
                            style: TextStyle(
                              fontSize: 11,
                              color: _autoScroll ? const Color(0xFF818CF8) : Colors.grey,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),

                // Console Output Window
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF030408),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFF1E2235)),
                    ),
                    child: currentLogs.isEmpty
                        ? const Center(
                            child: Text(
                              'No logs recorded yet.',
                              style: TextStyle(color: Colors.white38, fontSize: 12),
                            ),
                          )
                        : ListView.builder(
                            controller: _scrollController,
                            reverse: true, // keeps newest at bottom
                            physics: const BouncingScrollPhysics(),
                            itemCount: currentLogs.length,
                            itemBuilder: (context, index) {
                              final logItem = currentLogs[currentLogs.length - 1 - index];
                              final isErr = logItem.contains('[ERR]') || logItem.contains('Error');
                              final isWs = logItem.contains('[GeminiLive]');

                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2.0),
                                child: SelectableText(
                                  logItem,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11.5,
                                    height: 1.4,
                                    color: isErr
                                        ? const Color(0xFFF87171)
                                        : (isWs ? const Color(0xFF67E8F9) : const Color(0xFFCBD5E1)),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildBadge(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        '$label: $value',
        style: TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
