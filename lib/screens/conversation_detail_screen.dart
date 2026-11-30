import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/conversation_repository.dart';
import '../data/database.dart';
import '../models/persona.dart';
import '../models/session_state.dart';
import '../models/voice_profile.dart';
import '../providers/history_provider.dart';
import '../services/conversation_export_service.dart';
import '../services/error_service.dart';
import '../widgets/app_page.dart';
import '../widgets/app_snackbar.dart';

class ConversationDetailScreen extends ConsumerWidget {
  final int conversationId;

  const ConversationDetailScreen({super.key, required this.conversationId});

  static const List<String> _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  String _formatDate(DateTime at) {
    final h = at.hour.toString().padLeft(2, '0');
    final m = at.minute.toString().padLeft(2, '0');
    return '${_months[at.month - 1]} ${at.day}, ${at.year} · $h:$m';
  }

  String _formatDuration(int seconds) {
    if (seconds <= 0) return '--';
    final minutes = seconds ~/ 60;
    final rest = seconds % 60;
    return minutes == 0 ? '${rest}s' : '${minutes}m ${rest}s';
  }

  String _formatTime(DateTime at) {
    final h = at.hour.toString().padLeft(2, '0');
    final m = at.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  Future<void> _export(
    BuildContext context,
    WidgetRef ref,
    Conversation conversation,
    List<ConversationMessage> messages,
  ) async {
    HapticFeedback.lightImpact();

    if (messages.isEmpty) {
      AppSnackbar.showInfo(
        context,
        'This conversation has no turns to export.',
      );
      return;
    }

    final result = await ConversationExportService.exportConversation(
      transcripts: toTranscriptEntries(messages),
      persona: Persona.getById(conversation.personaId),
      voice: VoiceProfile.getById(conversation.voiceId),
      language: conversation.language,
      startedAt: conversation.startedAt,
    );

    if (!context.mounted) return;

    if (result.success) {
      AppSnackbar.showSuccess(
        context,
        'Exported ${result.turnCount} turns & copied Markdown to clipboard!',
      );
    } else {
      ErrorService.handleError(
        result.error ?? 'Export failed.',
        source: 'Export',
        context: context,
      );
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    HapticFeedback.lightImpact();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const PageConfirmationDialog(
        title: 'Delete this conversation?',
        message: 'It will be permanently removed from this device.',
        confirmLabel: 'Delete',
      ),
    );

    if (confirmed != true) return;

    try {
      await ref
          .read(conversationRepositoryProvider)
          .deleteConversation(conversationId);
      ref.invalidate(conversationCountProvider);
      if (!context.mounted) return;
      AppSnackbar.showSuccess(context, 'Conversation deleted.');
      context.pop();
    } catch (e) {
      if (!context.mounted) return;
      ErrorService.handleError(e, source: 'History', context: context);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PageColors.of(context);
    final conversationAsync = ref.watch(
      conversationByIdProvider(conversationId),
    );
    final messagesAsync = ref.watch(
      conversationMessagesProvider(conversationId),
    );
    final conversation = conversationAsync.value;
    final messages = messagesAsync.value;
    final loading = conversationAsync.isLoading || messagesAsync.isLoading;
    final error = conversationAsync.error ?? messagesAsync.error;

    if (error != null) {
      ErrorService.formatAndLogError(error, source: 'History');
    }

    return AppPage(
      title: conversation?.personaName ?? 'Conversation',
      actions: [
        PageIconButton(
          icon: Icons.download_rounded,
          tooltip: 'Export',
          onPressed:
              conversation == null || messages == null || messages.isEmpty
              ? null
              : () => _export(context, ref, conversation, messages),
        ),
        PageIconButton(
          icon: Icons.delete_outline_rounded,
          tooltip: 'Delete',
          color: colors.danger,
          onPressed: conversation == null ? null : () => _delete(context, ref),
        ),
      ],
      body: loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : error != null
          ? PageMessage(
              icon: Icons.error_outline_rounded,
              title: 'Could not load conversation',
              action: OutlinedButton(
                onPressed: () {
                  ref.invalidate(conversationByIdProvider(conversationId));
                  ref.invalidate(conversationMessagesProvider(conversationId));
                },
                child: const Text('Try again'),
              ),
            )
          : conversation == null
          ? const PageMessage(
              icon: Icons.history_rounded,
              title: 'Conversation not found',
            )
          : _buildTranscript(conversation, messages ?? const [], colors),
    );
  }

  Widget _buildTranscript(
    Conversation conversation,
    List<ConversationMessage> messages,
    PageColors colors,
  ) {
    final persona = Persona.getById(conversation.personaId);
    final turnCount = messages.length;
    final duration = _formatDuration(conversation.durationSeconds);

    return ListView.builder(
      padding: AppPage.contentPadding,
      itemCount: turnCount == 0 ? 2 : turnCount + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: PagePanel(
              child: Row(
                children: [
                  PageIcon(persona.iconData),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _formatDate(conversation.startedAt),
                          style: colors.label,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${conversation.voiceName} · ${conversation.language}',
                          style: colors.supporting,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '$turnCount turns · $duration',
                          style: colors.caption,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        if (turnCount == 0) {
          return const PageMessage(
            icon: Icons.chat_bubble_outline_rounded,
            title: 'No turns were recorded',
          );
        }
        final message = messages[index - 1];
        final isUser = message.speaker == Speaker.user;
        final speakerColor = isUser
            ? colors.accent
            : colors.dark
            ? const Color(0xFF7DD3FC)
            : const Color(0xFF03698D);
        return Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    isUser ? 'You' : conversation.personaName,
                    style: colors.caption.copyWith(
                      color: speakerColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(_formatTime(message.timestamp), style: colors.caption),
                ],
              ),
              const SizedBox(height: 6),
              SelectableText(
                message.content.trim(),
                style: colors.body.copyWith(fontSize: 15),
              ),
            ],
          ),
        );
      },
    );
  }
}
