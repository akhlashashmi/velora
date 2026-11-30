import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/conversation_repository.dart';
import '../models/persona.dart';
import '../providers/history_provider.dart';
import '../services/error_service.dart';
import '../widgets/app_page.dart';
import '../widgets/app_snackbar.dart';
import '../widgets/floating_scroll_header.dart';
import '../widgets/open_saved_conversation.dart';

class ConversationHistoryScreen extends ConsumerStatefulWidget {
  const ConversationHistoryScreen({super.key});

  @override
  ConsumerState<ConversationHistoryScreen> createState() =>
      _ConversationHistoryScreenState();
}

class _ConversationHistoryScreenState
    extends ConsumerState<ConversationHistoryScreen>
    with TickerProviderStateMixin {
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

  final TextEditingController _searchController = TextEditingController();
  late final ScrollController _scrollController;
  late final FloatingHeaderSnapConfiguration _snapConfig;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _snapConfig = FloatingHeaderSnapConfiguration(
      curve: Curves.easeOutCubic,
      duration: const Duration(milliseconds: 260),
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  String _dateLabel(DateTime at) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(at.year, at.month, at.day);
    final days = today.difference(day).inDays;
    if (days == 0) return 'Today';
    if (days == 1) return 'Yesterday';
    return '${_months[at.month - 1]} ${at.day}, ${at.year}';
  }

  String _timeLabel(DateTime at) {
    final h = at.hour.toString().padLeft(2, '0');
    final m = at.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  String _durationLabel(int seconds) {
    if (seconds <= 0) return '--';
    final minutes = seconds ~/ 60;
    final rest = seconds % 60;
    return minutes == 0 ? '${rest}s' : '${minutes}m ${rest}s';
  }

  Future<void> _confirmDeleteAll() async {
    HapticFeedback.lightImpact();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const PageConfirmationDialog(
        title: 'Delete all history?',
        message:
            'Every saved conversation will be permanently removed from this device.',
        confirmLabel: 'Delete all',
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await ref.read(conversationRepositoryProvider).deleteAllConversations();
      ref.invalidate(conversationCountProvider);
      if (!mounted) return;
      AppSnackbar.showSuccess(context, 'Conversation history cleared.');
    } catch (e) {
      if (!mounted) return;
      ErrorService.handleError(e, source: 'History', context: context);
    }
  }

  Future<void> _confirmDelete(ConversationSummary summary) async {
    HapticFeedback.lightImpact();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => PageConfirmationDialog(
        title: 'Delete chat with ${summary.personaName}?',
        message: 'This conversation will be permanently removed.',
        confirmLabel: 'Delete',
      ),
    );

    if (confirmed != true) return;

    try {
      await ref
          .read(conversationRepositoryProvider)
          .deleteConversation(summary.id);
      ref.invalidate(conversationCountProvider);
      if (!mounted) return;
      AppSnackbar.showSuccess(context, 'Conversation deleted.');
    } catch (e) {
      if (!mounted) return;
      ErrorService.handleError(e, source: 'History', context: context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final history = ref.watch(conversationHistoryProvider(_query));
    final hasQuery = _query.trim().isNotEmpty;

    return AppPage(
      title: 'Conversation history',
      actions: [
        PageIconButton(
          icon: Icons.delete_sweep_outlined,
          tooltip: 'Delete all history',
          color: colors.danger,
          onPressed: _confirmDeleteAll,
        ),
      ],
      body: CustomScrollView(
        controller: _scrollController,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          SliverPersistentHeader(
            floating: true,
            delegate: FloatingScrollHeaderDelegate(
              vsync: this,
              snapConfig: _snapConfig,
              height: 76,
              rebuildKey: _query,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  controller: _searchController,
                  onChanged: (value) => setState(() => _query = value),
                  style: colors.body,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Search inside conversations',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _query = '');
                            },
                          ),
                  ),
                ),
              ),
            ),
          ),
          ...history.when(
            loading: () => const [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ],
            error: (error, _) {
              ErrorService.formatAndLogError(error, source: 'History');
              return [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: PageMessage(
                    icon: Icons.error_outline_rounded,
                    title: 'Could not load history',
                    action: OutlinedButton(
                      onPressed: () =>
                          ref.invalidate(conversationHistoryProvider(_query)),
                      child: const Text('Try again'),
                    ),
                  ),
                ),
              ];
            },
            data: (items) {
              if (items.isEmpty) {
                return [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: PageMessage(
                      icon: hasQuery
                          ? Icons.search_off_rounded
                          : Icons.history_rounded,
                      title: hasQuery
                          ? 'No matches found'
                          : 'No conversations yet',
                      message: hasQuery
                          ? 'Try a different word or phrase.'
                          : 'Your completed voice calls will appear here.',
                    ),
                  ),
                ];
              }
              return [_buildSliverList(items)];
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSliverList(List<ConversationSummary> items) {
    final rows = <Object>[];
    String? lastLabel;
    for (final item in items) {
      final label = _dateLabel(item.startedAt);
      if (label != lastLabel) {
        rows.add(label);
        lastLabel = label;
      }
      rows.add(item);
    }

    return SliverPadding(
      padding: AppPage.contentPadding,
      sliver: SliverList.builder(
        itemCount: rows.length,
        itemBuilder: (context, index) {
          final row = rows[index];
          if (row is String) {
            return StaggeredCardEntrance(
              key: ValueKey('header_${_query}_$row'),
              index: index,
              child: Padding(
                padding: EdgeInsets.only(top: index == 0 ? 0 : 10),
                child: PageSectionLabel(row),
              ),
            );
          }

          final summary = row as ConversationSummary;
          return StaggeredCardEntrance(
            key: ValueKey('conv_${_query}_${summary.id}'),
            index: index,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _ConversationCard(
                summary: summary,
                timeLabel: _timeLabel(summary.startedAt),
                durationLabel: _durationLabel(summary.durationSeconds),
                onTap: () => openSavedConversation(context, ref, summary.id),
                onDelete: () => _confirmDelete(summary),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ConversationCard extends StatelessWidget {
  const _ConversationCard({
    required this.summary,
    required this.timeLabel,
    required this.durationLabel,
    required this.onTap,
    required this.onDelete,
  });

  final ConversationSummary summary;
  final String timeLabel;
  final String durationLabel;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final persona = Persona.getById(summary.conversation.personaId);
    final snippet = summary.matchSnippet ?? summary.preview;

    return PagePanel(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PageIcon(persona.iconData),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  summary.personaName,
                  style: colors.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  '${summary.voiceName} · ${summary.turnCount} turns · $durationLabel',
                  style: colors.caption,
                ),
                if (snippet.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    snippet,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: summary.matchSnippet == null
                        ? colors.supporting
                        : colors.supporting.copyWith(color: colors.accent),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 4),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(timeLabel, style: colors.caption),
              IconButton(
                tooltip: 'Delete conversation',
                icon: const Icon(Icons.delete_outline_rounded, size: 19),
                onPressed: onDelete,
                color: colors.muted,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
