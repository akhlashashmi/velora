import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/session_state.dart';
import '../providers/session_provider.dart';
import '../services/app_logger.dart';
import '../widgets/app_page.dart';
import '../widgets/app_snackbar.dart';
import '../widgets/settings_tile.dart';

class LogsScreen extends ConsumerStatefulWidget {
  const LogsScreen({super.key});

  @override
  ConsumerState<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends ConsumerState<LogsScreen> {
  final _scrollController = ScrollController();
  bool _autoScroll = true;
  String? _lastSeenEvent;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToNewest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _autoScroll && _scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final session = ref.watch(sessionProvider);
    final notifier = ref.read(sessionProvider.notifier);
    final healthy =
        session.callState == LiveCallState.listening ||
        session.callState == LiveCallState.speaking;

    return AppPage(
      title: 'Diagnostics',
      maxWidth: 860,
      actions: [
        PageIconButton(
          icon: Icons.refresh_rounded,
          tooltip: 'Reconnect call',
          onPressed: () async {
            await notifier.endCall();
            if (mounted) await notifier.startCall();
          },
        ),
      ],
      body: StreamBuilder<String>(
        stream: AppLogger.stream,
        builder: (context, snapshot) {
          final entries = List<String>.of(AppLogger.logs);
          final lastEvent = entries.lastOrNull;
          if (lastEvent != _lastSeenEvent) {
            if (_lastSeenEvent != null && _autoScroll) _scrollToNewest();
            _lastSeenEvent = lastEvent;
          }

          return CustomScrollView(
            controller: _scrollController,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                sliver: SliverList.list(
                  children: [
                    const PageSectionLabel('Live session'),
                    PagePanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 12,
                            runSpacing: 4,
                            children: [
                              Text(
                                session.callState.name,
                                style: colors.label.copyWith(
                                  color: colors.accent,
                                ),
                              ),
                              Text('gemini-3.8-live', style: colors.supporting),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 16,
                            runSpacing: 6,
                            children: [
                              Text(
                                healthy
                                    ? 'Handshake complete'
                                    : 'Handshake pending',
                                style: colors.caption,
                              ),
                              Text(
                                'Sent ${(session.audioBytesSent / 1024).toStringAsFixed(1)} KB',
                                style: colors.caption,
                              ),
                              Text(
                                'Received ${(session.audioBytesReceived / 1024).toStringAsFixed(1)} KB',
                                style: colors.caption,
                              ),
                              Text(
                                session.muted
                                    ? 'Mic muted'
                                    : !session.allowInterrupt &&
                                          session.isPlaying
                                    ? 'Mic paused'
                                    : 'Mic open',
                                style: colors.caption,
                              ),
                            ],
                          ),
                          if (session.error != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              AppLogger.redact(session.error!),
                              style: colors.supporting.copyWith(
                                color: colors.danger,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    SettingsTile(
                      icon: Icons.record_voice_over_rounded,
                      title: 'Voice interruption',
                      subtitle: 'Speak while Velora is replying',
                      trailing: Switch.adaptive(
                        value: session.allowInterrupt,
                        onChanged: notifier.setAllowInterrupt,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: () => notifier.sendText(
                            'Hello! Introduce yourself briefly in one sentence.',
                          ),
                          child: const Text('Test prompt'),
                        ),
                        OutlinedButton(
                          onPressed: notifier.sendDoneSpeaking,
                          child: const Text('Done speaking'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: [
                        Text('Events · ${entries.length}', style: colors.label),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            PageIconButton(
                              icon: _autoScroll
                                  ? Icons.vertical_align_bottom_rounded
                                  : Icons.pause_rounded,
                              tooltip: _autoScroll
                                  ? 'Pause auto-scroll'
                                  : 'Resume auto-scroll',
                              onPressed: () {
                                setState(() => _autoScroll = !_autoScroll);
                                if (_autoScroll) _scrollToNewest();
                              },
                            ),
                            PageIconButton(
                              icon: Icons.copy_rounded,
                              tooltip: 'Copy all logs',
                              onPressed: entries.isEmpty
                                  ? null
                                  : () {
                                      Clipboard.setData(
                                        ClipboardData(text: entries.join('\n')),
                                      );
                                      AppSnackbar.showSuccess(
                                        context,
                                        'Logs copied to clipboard.',
                                      );
                                    },
                            ),
                            PageIconButton(
                              icon: Icons.delete_outline_rounded,
                              tooltip: 'Clear logs',
                              onPressed: entries.isEmpty
                                  ? null
                                  : () {
                                      AppLogger.clear();
                                      setState(() {});
                                      AppSnackbar.showSuccess(
                                        context,
                                        'Logs cleared.',
                                      );
                                    },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                sliver: entries.isEmpty
                    ? const SliverToBoxAdapter(
                        child: PageMessage(
                          icon: Icons.terminal_rounded,
                          title: 'No events yet',
                          message: 'Live connection events will appear here.',
                        ),
                      )
                    : SliverList.builder(
                        itemCount: entries.length,
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          final isError =
                              entry.contains('[ERR]') ||
                              entry.contains('Error');
                          return DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.surface,
                              border: Border(
                                bottom: BorderSide(color: colors.border),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              child: SelectableText(
                                entry,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  height: 1.45,
                                  color: isError ? colors.danger : colors.text,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
