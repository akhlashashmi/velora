import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../models/persona.dart';
import '../models/session_state.dart';
import '../providers/session_provider.dart';
import '../providers/settings_provider.dart';
import '../services/audio_service.dart';
import '../services/error_service.dart';
import '../services/suggestion_service.dart';
import '../theme/app_colors.dart';
import '../widgets/app_snackbar.dart';
import '../widgets/open_saved_conversation.dart';
import '../widgets/velora_shimmer.dart';
import '../widgets/app_page.dart';
import '../data/conversation_repository.dart';
import '../providers/history_provider.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _agentIntroPrompted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showAgentUpdateIntroIfNeeded();
    });
  }

  Future<void> _showAgentUpdateIntroIfNeeded() async {
    if (_agentIntroPrompted || !mounted) return;
    await ref.read(settingsProvider.notifier).ready;
    if (!mounted) return;
    final settings = ref.read(settingsProvider);
    if (!settings.hasSeenOnboarding || settings.hasSeenAgentIntro) return;
    _agentIntroPrompted = true;
    await ref.read(settingsProvider.notifier).markAgentIntroSeen();
    if (!mounted) return;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = PageColors.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.border,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        gradient: AppColors.primaryGradient,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.auto_awesome_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Meet Velora Agent',
                            style: GoogleFonts.poppins(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              color: colors.text,
                            ),
                          ),
                          Text(
                            'Your voice companion can now take action.',
                            style: colors.supporting,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _AgentIntroRow(
                  icon: Icons.notifications_active_outlined,
                  title: 'Tasks & background reminders',
                  subtitle:
                      'Save reference tasks or timed reminders that alert you even when Velora is closed.',
                ),
                const SizedBox(height: 12),
                _AgentIntroRow(
                  icon: Icons.travel_explore_rounded,
                  title: 'Live web search & call control',
                  subtitle:
                      'Look up real-time information by voice and end calls naturally when you say goodbye.',
                ),
                const SizedBox(height: 12),
                _AgentIntroRow(
                  icon: Icons.verified_user_outlined,
                  title: 'Always asks before acting',
                  subtitle:
                      'Velora confirms every change with you first, and you can toggle any tool anytime.',
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton(
                    onPressed: () async {
                      await ref
                          .read(settingsProvider.notifier)
                          .setAgentToolsEnabled(true);
                      if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                      if (mounted) context.push('/settings/tools');
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      shape: const StadiumBorder(),
                      textStyle: GoogleFonts.inter(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('Enable Agent Actions & Set Up'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: TextButton(
                    onPressed: () async {
                      await ref
                          .read(settingsProvider.notifier)
                          .setAgentToolsEnabled(false);
                      if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: colors.muted,
                      shape: const StadiumBorder(),
                    ),
                    child: const Text('Keep Voice & Chat Only'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final audioService = ref.read(audioServiceProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final bool isSpeaking = session.isSpeaking;
    final bool isConnected = session.isSessionActive;
    final bool hasApiKey = (ref.watch(apiKeyProvider) ?? '').trim().isNotEmpty;

    // Listen for live call errors and display human-friendly snackbars
    ref.listen<SessionState>(sessionProvider, (prev, next) {
      if (next.callState == LiveCallState.error &&
          next.error != null &&
          next.error!.isNotEmpty &&
          next.error != prev?.error) {
        final lowerErr = next.error!.toLowerCase();
        final isApiKeyIssue = lowerErr.contains('api key');
        final isQuotaIssue =
            lowerErr.contains('quota') ||
            lowerErr.contains('billing') ||
            lowerErr.contains('resource_exhausted') ||
            lowerErr.contains('429');
        ErrorService.handleError(
          next.error!,
          source: 'LiveCall',
          context: context,
          actionLabel: isApiKeyIssue
              ? 'Enter Key'
              : isQuotaIssue
              ? 'Settings'
              : null,
          onAction: isApiKeyIssue
              ? () => context.push('/settings/api-key')
              : isQuotaIssue
              ? () => context.push('/settings')
              : null,
        );
      }
    });

    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xFF040407)
          : AppColors.lightBackground,
      drawer: const _HomeDrawer(),
      body: Stack(
        children: [
          // Background subtle ambient light cone with gentle breathing pulse
          Positioned(
            top: -120,
            left: 0,
            right: 0,
            height: 380,
            child: IgnorePointer(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 800),
                curve: Curves.easeInOut,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      (isDark
                              ? const Color(0xFF4338CA)
                              : const Color(0xFF818CF8))
                          .withValues(
                            alpha: isConnected
                                ? (isSpeaking ? 0.22 : 0.16)
                                : (isDark ? 0.08 : 0.12),
                          ),
                      (isDark
                              ? const Color(0xFF6D28D9)
                              : const Color(0xFFA78BFA))
                          .withValues(
                            alpha: isConnected
                                ? (isSpeaking ? 0.12 : 0.08)
                                : (isDark ? 0.03 : 0.06),
                          ),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.55, 1.0],
                  ),
                ),
              ),
            ),
          ),

          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 16.0,
                vertical: 12.0,
              ),
              child: Column(
                children: [
                  // Top Bar
                  _TopBar(isDark: isDark),

                  // First-time API key setup banner (auto-hides once key is saved)
                  AnimatedSize(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    child: !hasApiKey && !isConnected
                        ? Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: _ApiKeySetupBanner(
                              onTap: () => context.push('/settings/api-key'),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),

                  const SizedBox(height: 10),

                  // Hero Conversation Canvas
                  Expanded(child: _ConversationCanvas(session: session)),

                  const SizedBox(height: 6),

                  // Bottom Controls
                  _BottomControls(
                    session: session,
                    isConnected: isConnected,
                    isMicDisabled: !hasApiKey && !isConnected,
                    audioLevelNotifier: audioService.audioLevel,
                    onKeyboardTap: () {
                      HapticFeedback.lightImpact();
                      _openTextInputSheet(context, ref);
                    },
                    isDark: isDark,
                  ),

                  const SizedBox(height: 10),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openTextInputSheet(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => const _TextInputSheet(),
    );
  }
}

/// Helper that verifies the Gemini API key exists before attempting a call.
/// If missing, leads the user directly to the API key settings screen.
bool _ensureApiKey(BuildContext context, WidgetRef ref) {
  final apiKey = (ref.read(apiKeyProvider) ?? '').trim();
  if (apiKey.isEmpty) {
    HapticFeedback.mediumImpact();
    AppSnackbar.showError(
      context,
      'Gemini API key is required to start a call.',
      actionLabel: 'Enter Key',
      onAction: () => context.push('/settings/api-key'),
    );
    return false;
  }
  return true;
}

class _TextInputSheet extends ConsumerStatefulWidget {
  const _TextInputSheet();

  @override
  ConsumerState<_TextInputSheet> createState() => _TextInputSheetState();
}

class _TextInputSheetState extends ConsumerState<_TextInputSheet> {
  final TextEditingController _textController = TextEditingController();
  List<String> _suggestions = [];
  bool _isLoadingSuggestions = true;

  @override
  void initState() {
    super.initState();
    _fetchSuggestions();
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _fetchSuggestions() async {
    if (!mounted) return;
    setState(() => _isLoadingSuggestions = true);

    final apiKey = ref.read(apiKeyProvider) ?? '';
    final session = ref.read(sessionProvider);
    final persona = ref.read(selectedPersonaProvider);
    final language = ref.read(languageProvider);

    final results = await SuggestionService.generateSuggestions(
      apiKey: apiKey,
      transcripts: session.transcripts,
      persona: persona,
      language: language,
    );

    if (mounted) {
      setState(() {
        _suggestions = results;
        _isLoadingSuggestions = false;
      });
    }
  }

  void _send(String text) async {
    final clean = text.trim();
    if (clean.isEmpty) return;
    Navigator.of(context).pop();
    HapticFeedback.lightImpact();

    final notifier = ref.read(sessionProvider.notifier);
    final session = ref.read(sessionProvider);
    if (!session.isSessionActive) {
      if (!_ensureApiKey(context, ref)) return;
      await notifier.startCall();
    }
    notifier.sendText(clean);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: EdgeInsets.only(
        left: 20.0,
        right: 20.0,
        top: 14.0,
        bottom: MediaQuery.of(context).viewInsets.bottom + 18.0,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: isDark ? Colors.white24 : Colors.black26,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Type to Velora',
            style: GoogleFonts.poppins(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : AppColors.lightTextPrimary,
            ),
          ),
          const SizedBox(height: 12),

          // Horizontal list of suggestions
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                if (_isLoadingSuggestions && _suggestions.isEmpty) ...[
                  const _SuggestionPlaceholderTile(width: 85),
                  const _SuggestionPlaceholderTile(width: 120),
                  const _SuggestionPlaceholderTile(width: 95),
                ] else ...[
                  for (final suggestion in _suggestions)
                    Padding(
                      padding: const EdgeInsets.only(right: 8.0),
                      child: GestureDetector(
                        onTap: () => _send(suggestion),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 7.5,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppColors.darkCard
                                : AppColors.lightCard,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isDark
                                  ? AppColors.darkCardBorder
                                  : AppColors.lightCardBorder,
                            ),
                          ),
                          child: Text(
                            suggestion,
                            style: GoogleFonts.inter(
                              color: isDark
                                  ? AppColors.darkTextPrimary
                                  : AppColors.lightTextPrimary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Input composer row
          Row(
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.darkCard : AppColors.lightCard,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: isDark
                          ? AppColors.darkCardBorder
                          : AppColors.lightCardBorder,
                      width: 1.0,
                    ),
                  ),
                  child: TextField(
                    controller: _textController,
                    autofocus: true,
                    cursorColor: AppColors.primary,
                    style: GoogleFonts.inter(
                      color: isDark
                          ? AppColors.darkTextPrimary
                          : AppColors.lightTextPrimary,
                      fontSize: 15,
                    ),
                    textInputAction: TextInputAction.send,
                    onSubmitted: (val) => _send(val),
                    decoration: InputDecoration(
                      hintText: 'Type your message or question...',
                      hintStyle: GoogleFonts.inter(
                        color: isDark
                            ? AppColors.darkTextTertiary
                            : AppColors.lightTextSecondary,
                        fontSize: 14,
                      ),
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Container(
                width: 46,
                height: 46,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: AppColors.primaryGradient,
                ),
                child: IconButton(
                  icon: const Icon(
                    Icons.arrow_upward_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                  tooltip: 'Send',
                  onPressed: () => _send(_textController.text),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SuggestionPlaceholderTile extends StatelessWidget {
  final double width;

  const _SuggestionPlaceholderTile({required this.width});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
          width: width,
          height: 32,
          margin: const EdgeInsets.only(right: 8),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkCard : AppColors.lightCard,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark
                  ? AppColors.darkCardBorder
                  : AppColors.lightCardBorder,
            ),
          ),
        )
        .animate(onPlay: (controller) => controller.repeat(reverse: true))
        .shimmer(
          duration: 1200.ms,
          color: AppColors.primary.withValues(alpha: isDark ? 0.25 : 0.35),
        )
        .fade(begin: 0.4, end: 0.85, duration: 900.ms);
  }
}

// -----------------------------------------------------------------------------
// Top bar
// -----------------------------------------------------------------------------

class _TopBar extends ConsumerWidget {
  final bool isDark;

  const _TopBar({required this.isDark});

  /*
  Future<void> _exportConversation(BuildContext context, WidgetRef ref) async {
    HapticFeedback.lightImpact();
    final session = ref.read(sessionProvider);
    if (session.transcripts.isEmpty) {
      AppSnackbar.showInfo(
        context,
        'No conversation to export yet. Start chatting first!',
      );
      return;
    }

    final persona = ref.read(selectedPersonaProvider);
    final voice = ref.read(selectedVoiceProvider);
    final language = ref.read(languageProvider);

    final result = await ConversationExportService.exportConversation(
      transcripts: session.transcripts,
      persona: persona,
      voice: voice,
      language: language,
      startedAt: session.startedAt,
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

  void _clearConversation(BuildContext context, WidgetRef ref) {
    HapticFeedback.lightImpact();
    final session = ref.read(sessionProvider);
    if (session.transcripts.isEmpty) {
      AppSnackbar.showInfo(context, 'No conversation to clear.');
      return;
    }

    ref.read(sessionProvider.notifier).clearChat();
    AppSnackbar.showSuccess(context, 'Chat history cleared.');
  }
  */

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Left: Drawer icon + Velora title
          Builder(
            builder: (ctx) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    Scaffold.of(ctx).openDrawer();
                  },
                  alignment: Alignment.centerLeft,
                  style: IconButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(24, 48),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  tooltip: 'Open menu',
                  icon: Icon(
                    Icons.menu_rounded,
                    color: isDark ? Colors.white : AppColors.lightTextPrimary,
                  ),
                ),
                const SizedBox(width: 10),
                TextButton(
                onPressed: () {
                  HapticFeedback.lightImpact();
                  Scaffold.of(ctx).openDrawer();
                },
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  minimumSize: const Size(0, 48),
                  foregroundColor: isDark
                      ? Colors.white
                      : AppColors.lightTextPrimary,
                  textStyle: GoogleFonts.poppins(
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                child: const Text('Velora AI'),
              ),
            ],
          ),
        ),

        // Right: More Options Dropdown (Download chat & Clear chat) - temporarily hidden
        /*
        Theme(
          data: Theme.of(context).copyWith(
            cardColor: isDark
                ? const Color(0xFF131726)
                : const Color(0xFFFFFFFF),
          ),
          child: PopupMenuButton<String>(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            icon: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0F1322)
                    : const Color(0xFFF1F5F9),
                shape: BoxShape.circle,
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF1E2638)
                      : const Color(0xFFE2E8F0),
                  width: 1.0,
                ),
              ),
              child: Icon(
                Icons.more_vert_rounded,
                color: isDark
                    ? const Color(0xFF94A3B8)
                    : const Color(0xFF64748B),
                size: 20,
              ),
            ),
            tooltip: 'More options',
            color: isDark ? const Color(0xFF131726) : const Color(0xFFFFFFFF),
            elevation: isDark ? 8 : 4,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: isDark
                    ? const Color(0xFF262E47)
                    : const Color(0xFFE2E8F0),
                width: 1.0,
              ),
            ),
            onSelected: (value) {
              if (value == 'download') {
                _exportConversation(context, ref);
              } else if (value == 'clear') {
                _clearConversation(context, ref);
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem<String>(
                value: 'download',
                child: Row(
                  children: [
                    const Icon(
                      Icons.download_rounded,
                      color: Color(0xFF6366F1),
                      size: 19,
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Download chat',
                      style: GoogleFonts.inter(
                        color: isDark
                            ? Colors.white
                            : AppColors.lightTextPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'clear',
                child: Row(
                  children: [
                    const Icon(
                      Icons.delete_outline_rounded,
                      color: Color(0xFFEF4444),
                      size: 19,
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Clear chat',
                      style: GoogleFonts.inter(
                        color: isDark
                            ? Colors.white
                            : AppColors.lightTextPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        */
      ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Conversation Canvas
// -----------------------------------------------------------------------------

class _ConversationCanvas extends ConsumerStatefulWidget {
  final SessionState session;

  const _ConversationCanvas({required this.session});

  @override
  ConsumerState<_ConversationCanvas> createState() =>
      _ConversationCanvasState();
}

class _ConversationCanvasState extends ConsumerState<_ConversationCanvas> {
  static const int _pageSize = 30;

  late final ScrollController _scrollController;
  int? _lastConversationId;
  int _visibleLimit = _pageSize;
  bool _loadingOlder = false;

  SessionState get session => widget.session;

  @override
  void initState() {
    super.initState();
    _lastConversationId = widget.session.conversationId;
    _scrollController = ScrollController()..addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant _ConversationCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.session.conversationId != _lastConversationId) {
      _lastConversationId = widget.session.conversationId;
      _visibleLimit = _pageSize;
      _loadingOlder = false;
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _loadingOlder) return;
    final total = widget.session.transcripts.length;
    if (_visibleLimit >= total) return;
    final pos = _scrollController.position;
    // ListView is reversed, so maxScrollExtent is the top (older messages).
    if (pos.pixels >= pos.maxScrollExtent - 180) {
      setState(() => _loadingOlder = true);
      Future<void>.delayed(const Duration(milliseconds: 140), () {
        if (!mounted) return;
        setState(() {
          _visibleLimit += _pageSize;
          _loadingOlder = false;
        });
      });
    }
  }

  String _formatTime(DateTime dt) {
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final entries = session.transcripts;
    final persona = ref.watch(selectedPersonaProvider);
    final openingId = ref.watch(openingSavedConversationProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (openingId != null && entries.isEmpty) {
      return ListView.builder(
        reverse: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 8.0),
        itemCount: 4,
        itemBuilder: (_, index) =>
            TranscriptTurnShimmerRow(isAssistant: index.isEven),
      );
    }

    return entries.isEmpty
        ? _buildEmptyState(context, ref, isDark)
        : _buildConversationList(context, entries, persona, isDark);
  }

  Widget _buildEmptyState(BuildContext context, WidgetRef ref, bool isDark) {
    final hasApiKey = (ref.watch(apiKeyProvider) ?? '').trim().isNotEmpty;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'How can I help you today?',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white : AppColors.lightTextPrimary,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              hasApiKey
                  ? 'Tap the mic to start a live voice conversation'
                  : 'Add your free Gemini API key above to start talking',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 13.5,
                color: isDark
                    ? const Color(0xFF64748B)
                    : AppColors.lightTextSecondary,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConversationList(
    BuildContext context,
    List<TranscriptEntry> entries,
    Persona persona,
    bool isDark,
  ) {
    return ShaderMask(
      shaderCallback: (Rect bounds) {
        return const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.black,
            Colors.black,
            Colors.transparent,
          ],
          stops: [0.0, 0.04, 0.96, 1.0],
        ).createShader(bounds);
      },
      blendMode: BlendMode.dstIn,
      child: ListView.builder(
        controller: _scrollController,
        reverse: true, // Anchor latest turn to bottom
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 8.0),
        itemCount: (entries.length < _visibleLimit
                ? entries.length
                : _visibleLimit) +
            (entries.length > _visibleLimit ? 2 : 0),
        itemBuilder: (context, index) {
          final visibleCount =
              entries.length < _visibleLimit ? entries.length : _visibleLimit;
          if (index >= visibleCount) {
            return TranscriptTurnShimmerRow(isAssistant: index.isEven);
          }
          final entry = entries[entries.length - 1 - index];
          final isUser = entry.speaker == Speaker.user;
          final isLatest = index == 0;

          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 10.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Minimal Speaker Header: Name + pulsing indicator + timestamp
                Row(
                  children: [
                    Text(
                      isUser ? 'You' : persona.name,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: isUser
                            ? (isDark
                                  ? const Color(0xFF818CF8)
                                  : const Color(0xFF4F46E5))
                            : (isDark
                                  ? const Color(0xFF38BDF8)
                                  : const Color(0xFF0284C7)),
                        letterSpacing: 0.2,
                      ),
                    ),
                    if (!isUser && isLatest && session.isSpeaking) ...[
                      const SizedBox(width: 6),
                      Container(
                            width: 5,
                            height: 5,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color(0xFFA855F7),
                            ),
                          )
                          .animate(onPlay: (c) => c.repeat(reverse: true))
                          .scale(
                            begin: const Offset(0.7, 0.7),
                            end: const Offset(1.4, 1.4),
                            duration: 600.ms,
                          ),
                    ],
                    const SizedBox(width: 8),
                    Text(
                      _formatTime(entry.timestamp),
                      style: GoogleFonts.inter(
                        fontSize: 10.5,
                        color: isDark
                            ? const Color(0xFF475569)
                            : const Color(0xFF94A3B8),
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),

                if (!isUser && entry.actions.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  _InlineTurnActions(
                    actions: entry.actions,
                    isDark: isDark,
                  ),
                ],

                if (entry.text.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),

                  // Pure flowing text optimized for maximum readability
                  SelectableText(
                    entry.text.trim(),
                    style: GoogleFonts.inter(
                      fontSize: isUser ? 15.5 : 16.0,
                      height: isUser ? 1.55 : 1.35,
                      fontWeight: FontWeight.w400,
                      color: isUser
                          ? (isDark
                                ? const Color(0xFFCBD5E1)
                                : AppColors.lightTextSecondary)
                          : (isDark
                                ? const Color(0xFFF8FAFC)
                                : AppColors.lightTextPrimary),
                    ),
                  ),
                ],
              ],
            ),
          ).animate().fadeIn(duration: 180.ms);
        },
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Bottom Controls: Keyboard, Glowing Mic, End/Start
// -----------------------------------------------------------------------------

class _BottomControls extends ConsumerStatefulWidget {
  final SessionState session;
  final bool isConnected;
  final bool isMicDisabled;
  final ValueListenable<double>? audioLevelNotifier;
  final VoidCallback onKeyboardTap;
  final bool isDark;

  const _BottomControls({
    required this.session,
    required this.isConnected,
    this.isMicDisabled = false,
    this.audioLevelNotifier,
    required this.onKeyboardTap,
    required this.isDark,
  });

  @override
  ConsumerState<_BottomControls> createState() => _BottomControlsState();
}

class _BottomControlsState extends ConsumerState<_BottomControls>
    with SingleTickerProviderStateMixin {
  late AnimationController _spreadController;
  late Animation<double> _slideAnimation;
  late Animation<double> _scaleAnimation;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    final bool isExpanded =
        widget.session.isSessionActive ||
        widget.session.callState == LiveCallState.connecting;

    _spreadController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 440),
      value: isExpanded ? 1.0 : 0.0,
    );

    _slideAnimation = CurvedAnimation(
      parent: _spreadController,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    );

    _scaleAnimation = CurvedAnimation(
      parent: _spreadController,
      curve: const Interval(0.0, 0.90, curve: Curves.easeOutBack),
      reverseCurve: const Interval(0.1, 1.0, curve: Curves.easeInBack),
    );

    _fadeAnimation = CurvedAnimation(
      parent: _spreadController,
      curve: const Interval(0.0, 0.65, curve: Curves.easeOut),
      reverseCurve: const Interval(0.35, 1.0, curve: Curves.easeIn),
    );
  }

  @override
  void didUpdateWidget(covariant _BottomControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasExpanded =
        oldWidget.session.isSessionActive ||
        oldWidget.session.callState == LiveCallState.connecting;
    final isExpanded =
        widget.session.isSessionActive ||
        widget.session.callState == LiveCallState.connecting;

    if (isExpanded != wasExpanded) {
      if (isExpanded) {
        _spreadController.forward();
      } else {
        _spreadController.reverse();
      }
    }
  }

  @override
  void dispose() {
    _spreadController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final notifier = ref.read(sessionProvider.notifier);
    final isConnecting = widget.session.callState == LiveCallState.connecting;

    return SizedBox(
      width: double.infinity,
      height: 104,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final double totalWidth = constraints.maxWidth;
          final double centerX = totalWidth / 2;
          const double centerY = 52.0;

          // Target distance between center mic and side buttons
          final double maxSpreadDistance = totalWidth < 340 ? 92.0 : 108.0;
          const double buttonRadius = 27.0; // 54 / 2
          const double micRadius = 52.0; // 104 / 2

          return AnimatedBuilder(
            animation: _spreadController,
            builder: (context, child) {
              final double spread = _slideAnimation.value;
              final double scale = _scaleAnimation.value.clamp(0.0, 1.20);
              final double opacity = _fadeAnimation.value.clamp(0.0, 1.0);
              final bool isVisible = _spreadController.value > 0.005;
              final double distance = maxSpreadDistance * spread;

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  // 1. Left: Keyboard text input button (Positioned physically on left)
                  if (isVisible)
                    Positioned(
                      left: centerX - distance - buttonRadius,
                      top: centerY - buttonRadius,
                      width: 54,
                      height: 54,
                      child: Opacity(
                        opacity: opacity,
                        child: Transform.scale(
                          scale: scale,
                          child: IgnorePointer(
                            ignoring: _spreadController.value < 0.25,
                            child: _ControlCircleButton(
                              icon: Icons.keyboard_rounded,
                              tooltip: 'Type message',
                              onPressed: widget.onKeyboardTap,
                              size: 54,
                              color: widget.isDark
                                  ? const Color(0xFF0C0E17)
                                  : const Color(0xFFFFFFFF),
                              iconColor: widget.isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF475569),
                              borderColor: widget.isDark
                                  ? const Color(0xFF1E2235)
                                  : const Color(0xFFE2E8F0),
                            ),
                          ),
                        ),
                      ),
                    ),

                  // 2. Right: Phone call end button (Positioned physically on right)
                  if (isVisible)
                    Positioned(
                      left: centerX + distance - buttonRadius,
                      top: centerY - buttonRadius,
                      width: 54,
                      height: 54,
                      child: Opacity(
                        opacity: opacity,
                        child: Transform.scale(
                          scale: scale,
                          child: IgnorePointer(
                            ignoring: _spreadController.value < 0.25,
                            child: _ControlCircleButton(
                              icon: Icons.call_end_rounded,
                              tooltip: 'End call',
                              color: widget.isDark
                                  ? const Color(0xFF271015)
                                  : const Color(0xFFFEE2E2),
                              iconColor: widget.isDark
                                  ? const Color(0xFFF87171)
                                  : const Color(0xFFDC2626),
                              borderColor: widget.isDark
                                  ? const Color(0xFF5B1E28)
                                  : const Color(0xFFFCA5A5),
                              onPressed: () {
                                notifier.endCall();
                              },
                              size: 54,
                            ),
                          ),
                        ),
                      ),
                    ),

                  // 3. Center: Glowing Mic Button (Positioned at exact center)
                  Positioned(
                    left: centerX - micRadius,
                    top: centerY - micRadius,
                    width: 104,
                    height: 104,
                    child: Opacity(
                      opacity: widget.isMicDisabled ? 0.38 : 1.0,
                      child: IgnorePointer(
                        ignoring: widget.isMicDisabled,
                        child: _GlowingCenterMic(
                          callState: widget.session.callState,
                          isMuted: widget.session.muted,
                          isActive: widget.isConnected,
                          isSpeaking: widget.session.isPlaying,
                          audioLevelNotifier: widget.audioLevelNotifier,
                          isDark: widget.isDark,
                          onTap: () {
                            if (widget.isMicDisabled) return;
                            if (isConnecting) {
                              notifier.endCall();
                            } else if (widget.session.callState ==
                                LiveCallState.error) {
                              if (!_ensureApiKey(context, ref)) return;
                              notifier.startCall();
                            } else if (widget.isConnected) {
                              notifier.toggleMute();
                            } else {
                              if (!_ensureApiKey(context, ref)) return;
                              notifier.startCall();
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _GlowingCenterMic extends StatefulWidget {
  final LiveCallState callState;
  final bool isMuted;
  final bool isActive;
  final bool isSpeaking;
  final ValueListenable<double>? audioLevelNotifier;
  final bool isDark;
  final VoidCallback onTap;

  const _GlowingCenterMic({
    required this.callState,
    required this.isMuted,
    required this.isActive,
    required this.isSpeaking,
    this.audioLevelNotifier,
    required this.isDark,
    required this.onTap,
  });

  @override
  State<_GlowingCenterMic> createState() => _GlowingCenterMicState();
}

class _GlowingCenterMicState extends State<_GlowingCenterMic>
    with TickerProviderStateMixin {
  late AnimationController _rippleController;
  late AnimationController _spinController;

  @override
  void initState() {
    super.initState();
    _rippleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();

    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );

    if (widget.callState == LiveCallState.connecting) {
      _spinController.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant _GlowingCenterMic oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.callState == LiveCallState.connecting) {
      if (!_spinController.isAnimating) {
        _spinController.repeat();
      }
    } else {
      if (_spinController.isAnimating) {
        _spinController.stop();
      }
    }
  }

  @override
  void dispose() {
    _rippleController.dispose();
    _spinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final isConnecting = widget.callState == LiveCallState.connecting;
    final isError = widget.callState == LiveCallState.error;
    final isMuted = widget.isMuted && widget.isActive;
    final isActiveAndLive =
        widget.isActive && !isMuted && !isConnecting && !isError;

    final listenables = <Listenable>[_rippleController, _spinController];
    if (widget.audioLevelNotifier != null) {
      listenables.add(widget.audioLevelNotifier!);
    }

    final ringGradient = isError
        ? const LinearGradient(colors: [Color(0xFFEF4444), Color(0xFF991B1B)])
        : (isMuted
              ? const LinearGradient(
                  colors: [Color(0xFFF43F5E), Color(0xFFE11D48)],
                )
              : (isActiveAndLive
                    ? const LinearGradient(
                        colors: [
                          Color(0xFF60A5FA),
                          Color(0xFFA855F7),
                          Color(0xFFEC4899),
                        ],
                      )
                    : LinearGradient(
                        colors: isDark
                            ? [const Color(0xFF334155), const Color(0xFF475569)]
                            : [
                                const Color(0xFFCBD5E1),
                                const Color(0xFF94A3B8),
                              ],
                      )));

    return GestureDetector(
      onTap: () {
        HapticFeedback.mediumImpact();
        widget.onTap();
      },
      child: AnimatedBuilder(
        animation: Listenable.merge(listenables),
        builder: (context, child) {
          final rippleProgress = _rippleController.value;
          final audioVal = widget.audioLevelNotifier?.value ?? 0.0;
          final pulseScale =
              1.0 +
              (isActiveAndLive ? (audioVal * 0.10) : 0.0) +
              (widget.isSpeaking
                  ? math.sin(rippleProgress * 2 * math.pi) * 0.035
                  : 0.0);

          return SizedBox(
            width: 104,
            height: 104,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // 1. Radiating acoustic ripple waves when active and live
                if (isActiveAndLive) ...[
                  for (int i = 0; i < 2; i++)
                    _buildRippleRing(
                      progress: (rippleProgress + (i * 0.5)) % 1.0,
                      audioVal: audioVal,
                    ),
                ],

                // 2. Connecting State: Circulating 360° rotating sweep gradient ring
                if (isConnecting)
                  RotationTransition(
                    turns: _spinController,
                    child: Container(
                      width: 86,
                      height: 86,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: SweepGradient(
                          colors: [
                            Color(0x0038BDF8),
                            Color(0xFF38BDF8),
                            Color(0xFFA855F7),
                            Color(0xFFEC4899),
                            Color(0x0038BDF8),
                          ],
                          stops: [0.0, 0.45, 0.75, 0.95, 1.0],
                        ),
                      ),
                    ),
                  ),

                // 3. Center glowing button
                Transform.scale(
                  scale: pulseScale,
                  child: Container(
                    width: 78,
                    height: 78,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        if (isActiveAndLive) ...[
                          BoxShadow(
                            color: const Color(0xFF8B5CF6).withValues(
                              alpha:
                                  (widget.isSpeaking ? 0.50 : 0.28) +
                                  (audioVal * 0.35),
                            ),
                            blurRadius:
                                (widget.isSpeaking ? 30 : 20) + (audioVal * 15),
                            spreadRadius:
                                (widget.isSpeaking ? 4 : 2) + (audioVal * 4),
                          ),
                          BoxShadow(
                            color: const Color(
                              0xFF3B82F6,
                            ).withValues(alpha: 0.25),
                            blurRadius: 18,
                          ),
                        ] else if (isConnecting) ...[
                          BoxShadow(
                            color: const Color(
                              0xFF38BDF8,
                            ).withValues(alpha: 0.40),
                            blurRadius: 22,
                            spreadRadius: 2,
                          ),
                        ] else if (isMuted) ...[
                          BoxShadow(
                            color: const Color(
                              0xFFF43F5E,
                            ).withValues(alpha: 0.30),
                            blurRadius: 18,
                          ),
                        ] else if (isError) ...[
                          BoxShadow(
                            color: const Color(
                              0xFFEF4444,
                            ).withValues(alpha: 0.50),
                            blurRadius: 24,
                            spreadRadius: 3,
                          ),
                        ],
                      ],
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(2.2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: ringGradient,
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isError
                              ? (isDark
                                    ? const Color(0xFF280B0E)
                                    : const Color(0xFFFEF2F2))
                              : (isMuted
                                    ? (isDark
                                          ? const Color(0xFF1F0B0E)
                                          : const Color(0xFFFFF1F2))
                                    : (isDark
                                          ? const Color(0xFF080911)
                                          : const Color(0xFFFFFFFF))),
                        ),
                        child: Center(
                          child: _buildMicContent(
                            isConnecting,
                            isError,
                            isMuted,
                            isActiveAndLive,
                            isDark,
                          ),
                        ),
                      ),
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

  Widget _buildRippleRing({
    required double progress,
    required double audioVal,
  }) {
    final double ringSize = 78 + (progress * 26);
    final double alpha = ((1.0 - progress) * (0.28 + (audioVal * 0.45))).clamp(
      0.0,
      0.75,
    );

    return Container(
      width: ringSize,
      height: ringSize,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: const Color(0xFF818CF8).withValues(alpha: alpha),
          width: math.max(1.0, 1.8 - (progress * 1.0)),
        ),
      ),
    );
  }

  Widget _buildMicContent(
    bool isConnecting,
    bool isError,
    bool isMuted,
    bool isActiveAndLive,
    bool isDark,
  ) {
    const double iconSize = 30;

    // 1. Connecting State
    if (isConnecting) {
      return Icon(
            Icons.mic_rounded,
            color: isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7),
            size: iconSize,
          )
          .animate(onPlay: (c) => c.repeat(reverse: true))
          .scale(
            begin: const Offset(0.88, 0.88),
            end: const Offset(1.10, 1.10),
            duration: 800.ms,
          );
    }

    // 2. Error / Failed State (Distinct from muted look)
    if (isError) {
      return Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          Icon(
            Icons.mic_off_rounded,
            color: isDark ? const Color(0xFFEF4444) : const Color(0xFFDC2626),
            size: iconSize,
          ),
          Positioned(
            right: -6,
            top: -6,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFFDC2626),
              ),
              child: const Icon(
                Icons.close_rounded,
                color: Colors.white,
                size: 11,
              ),
            ),
          ),
        ],
      );
    }

    // 3. Muted State
    if (isMuted) {
      return Icon(
        Icons.mic_off_rounded,
        color: isDark ? const Color(0xFFFB7185) : const Color(0xFFE11D48),
        size: iconSize,
      );
    }

    // 4. Speaking State (AI speaking)
    if (widget.isSpeaking) {
      return ShaderMask(
        shaderCallback: (bounds) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF472B6), Color(0xFFA855F7), Color(0xFF60A5FA)],
        ).createShader(bounds),
        child: const Icon(
          Icons.mic_rounded,
          color: Colors.white,
          size: iconSize,
        ),
      );
    }

    // 5. Active & Live State
    if (isActiveAndLive) {
      return ShaderMask(
        shaderCallback: (bounds) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF3B82F6), Color(0xFF8B5CF6)],
        ).createShader(bounds),
        child: const Icon(
          Icons.mic_rounded,
          color: Colors.white,
          size: iconSize,
        ),
      );
    }

    // 6. Normal Idle State
    return Icon(
      Icons.mic_rounded,
      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF4F46E5),
      size: iconSize,
    );
  }
}

class _ControlCircleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final double size;
  final String? tooltip;
  final Color? color;
  final Color? iconColor;
  final Color? borderColor;

  const _ControlCircleButton({
    required this.icon,
    required this.onPressed,
    required this.size,
    this.tooltip,
    this.color,
    this.iconColor,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final btnColor =
        color ?? (isDark ? const Color(0xFF0C0E17) : const Color(0xFFFFFFFF));
    final btnBorder =
        borderColor ??
        (isDark ? const Color(0xFF1E2235) : const Color(0xFFE2E8F0));
    final btnIconColor =
        iconColor ??
        (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569));

    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip ?? '',
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            splashColor: btnIconColor.withValues(alpha: 0.18),
            highlightColor: btnIconColor.withValues(alpha: 0.10),
            onTap: () {
              HapticFeedback.lightImpact();
              onPressed?.call();
            },
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: btnColor,
                border: Border.all(color: btnBorder, width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: isDark
                        ? Colors.black.withValues(alpha: 0.35)
                        : Colors.black.withValues(alpha: 0.08),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Center(
                child: Icon(icon, color: btnIconColor, size: size * 0.44),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Side Drawer (Menu)
// -----------------------------------------------------------------------------

class _HomeDrawer extends ConsumerStatefulWidget {
  const _HomeDrawer();

  @override
  ConsumerState<_HomeDrawer> createState() => _HomeDrawerState();
}

class _HomeDrawerState extends ConsumerState<_HomeDrawer> {
  static const int _pageSize = 15;

  late final ScrollController _scrollController;
  int _limit = _pageSize;
  bool _isScrolled = false;
  List<ConversationSummary> _cachedConversations = const [];

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController()..addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final nextScrolled = position.pixels > 8;
    if (nextScrolled != _isScrolled) {
      setState(() => _isScrolled = nextScrolled);
    }
    if (position.pixels >= position.maxScrollExtent - 160 &&
        _cachedConversations.length >= _limit) {
      setState(() {
        _limit += _pageSize;
      });
    }
  }

  Future<void> _showConversationMenu(
    BuildContext context,
    ConversationSummary conversation,
    String title,
    Color drawerBg,
    PageColors colors,
  ) async {
    HapticFeedback.mediumImpact();
    final shouldDelete = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.56),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: Container(
              decoration: BoxDecoration(
                color: drawerBg,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 10),
                  Center(
                    child: Container(
                      width: 34,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.muted.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: colors.label.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${conversation.personaName} · ${conversation.turnCount} ${conversation.turnCount == 1 ? 'message' : 'messages'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: colors.supporting,
                        ),
                      ],
                    ),
                  ),
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: 14,
                    endIndent: 14,
                    color: colors.border,
                  ),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(22),
                      ),
                      onTap: () => Navigator.of(sheetContext).pop(true),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 15,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppColors.error.withValues(alpha: 0.14),
                                border: Border.all(
                                  color: AppColors.error.withValues(alpha: 0.28),
                                ),
                              ),
                              child: const Icon(
                                Icons.delete_outline_rounded,
                                size: 18,
                                color: AppColors.error,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              'Delete conversation',
                              style: colors.label.copyWith(
                                color: AppColors.error,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    if (shouldDelete != true || !mounted) return;
    try {
      final isCurrent =
          ref.read(sessionProvider).conversationId == conversation.id;
      await ref
          .read(conversationRepositoryProvider)
          .deleteConversation(conversation.id);
      if (isCurrent) {
        await ref.read(sessionProvider.notifier).clearChat();
      }
      if (!mounted) return;
      setState(() {
        _cachedConversations = _cachedConversations
            .where((c) => c.id != conversation.id)
            .toList();
      });
      ref.invalidate(paginatedDrawerConversationsProvider(_limit));
      ref.invalidate(conversationCountProvider);
      if (!context.mounted) return;
      AppSnackbar.showSuccess(context, 'Conversation deleted.');
    } catch (e) {
      if (!context.mounted) return;
      ErrorService.handleError(e, source: 'History', context: context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final drawerBg = colors.dark ? const Color(0xFF0A0C14) : colors.background;
    final recent = ref.watch(paginatedDrawerConversationsProvider(_limit));
    final currentId = ref.watch(
      sessionProvider.select((s) => s.conversationId),
    );
    final openingId = ref.watch(openingSavedConversationProvider);

    if (recent.hasValue) {
      _cachedConversations = recent.value!;
    }

    void navigate(String path) {
      final router = GoRouter.of(context);
      Navigator.of(context).pop();
      router.push(path);
    }

    Future<void> startNewConversation() async {
      Navigator.of(context).pop();
      await ref.read(sessionProvider.notifier).clearChat();
    }

    final visible = _cachedConversations
        .where((c) => c.turnCount > 0)
        .take(_limit)
        .toList();
    final isLoadingMore = recent.isLoading && _cachedConversations.isNotEmpty;

    return Drawer(
      width: MediaQuery.sizeOf(context).width.clamp(0, 360).toDouble() - 28,
      backgroundColor: drawerBg,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Text(
                  'Velora AI',
                  style: GoogleFonts.poppins(
                    color: colors.text,
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              Expanded(
                child: Stack(
                  children: [
                    ShaderMask(
                      shaderCallback: (bounds) => const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black,
                          Colors.black,
                          Colors.transparent,
                        ],
                        stops: [0.0, 0.93, 1.0],
                      ).createShader(bounds),
                      blendMode: BlendMode.dstIn,
                      child: CustomScrollView(
                        key: const PageStorageKey('drawer-unified-scroll'),
                        controller: _scrollController,
                        physics: const ClampingScrollPhysics(),

                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 6, bottom: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _DrawerAction(
                                key: const ValueKey('drawer-new-conversation'),
                                icon: Icons.maps_ugc_rounded,
                                label: 'New',
                                onTap: startNewConversation,
                              ),
                              _DrawerAction(
                                key: const ValueKey('drawer-personas'),
                                icon: Icons.auto_awesome_outlined,
                                label: 'Personas',
                                onTap: () => navigate('/settings/personas'),
                              ),
                              _DrawerAction(
                                key: const ValueKey('drawer-reminders'),
                                icon: Icons.notifications_active_outlined,
                                label: 'Tasks & Reminders',
                                onTap: () => navigate('/reminders'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      SliverPersistentHeader(
                        pinned: true,
                        delegate: _DrawerStickySectionHeader(
                          title: 'History',
                          backgroundColor: drawerBg,
                          colors: colors,
                        ),
                      ),
                      if (recent.hasError && _cachedConversations.isEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: PageMessage(
                              key: const ValueKey('drawer-error'),
                              icon: Icons.history_rounded,
                              title: 'Couldn’t load conversations',
                              message: 'Please try again.',
                              action: TextButton(
                                onPressed: () => ref.invalidate(
                                  paginatedDrawerConversationsProvider(_limit),
                                ),
                                child: const Text('Retry'),
                              ),
                            ),
                          ),
                        )
                      else if (!recent.hasValue && _cachedConversations.isEmpty)
                        const SliverToBoxAdapter(
                          child: DrawerHistoryShimmerList(
                            key: ValueKey('drawer-shimmer'),
                            count: 6,
                          ),
                        )
                      else if (visible.isEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            key: const ValueKey('drawer-empty'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Text(
                              'Your conversations will appear here.',
                              style: colors.supporting,
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.only(bottom: 16),
                          sliver: SliverList.builder(
                            itemCount: visible.length + (isLoadingMore ? 2 : 0),
                            itemBuilder: (context, index) {
                              if (index >= visible.length) {
                                return DrawerHistoryShimmerRow(
                                  widthFactor: index.isEven ? 0.78 : 0.62,
                                );
                              }
                              final conversation = visible[index];
                              final selected = currentId == conversation.id;
                              final title = conversation.preview.isNotEmpty
                                  ? conversation.preview
                                  : conversation.personaName;
                              return Semantics(
                                selected: selected,
                                child: Material(
                                  color: Colors.transparent,
                                  borderRadius: BorderRadius.circular(12),
                                  child: InkWell(
                                    key: ValueKey(
                                      'drawer-conversation-${conversation.id}',
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: openingId != null
                                        ? null
                                        : () => openSavedConversation(
                                            context,
                                            ref,
                                            conversation.id,
                                          ),
                                    onLongPress: openingId != null
                                        ? null
                                        : () => _showConversationMenu(
                                            context,
                                            conversation,
                                            title,
                                            drawerBg,
                                            colors,
                                          ),
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minHeight: 38,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 8,
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                title,
                                                style:
                                                    (selected
                                                            ? colors.label
                                                            : colors.supporting)
                                                        .copyWith(
                                                          fontSize: 13.5,
                                                          fontWeight: selected
                                                              ? FontWeight.w500
                                                              : FontWeight.w400,
                                                          color: colors.text,
                                                          height: 1.35,
                                                        ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            if (selected) ...[
                                              const SizedBox(width: 10),
                                              Container(
                                                width: 6,
                                                height: 6,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: colors.accent,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        ],
                      ),
                    ),
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: 16,
                      child: IgnorePointer(
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 160),
                          opacity: _isScrolled ? 1.0 : 0.0,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  drawerBg,
                                  drawerBg.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              _DrawerAction(
                icon: Icons.tune_rounded,
                label: 'Settings',
                onTap: () => navigate('/settings'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DrawerStickySectionHeader extends SliverPersistentHeaderDelegate {
  _DrawerStickySectionHeader({
    required this.title,
    required this.backgroundColor,
    required this.colors,
  });

  final String title;
  final Color backgroundColor;
  final PageColors colors;

  @override
  double get minExtent => 40;

  @override
  double get maxExtent => 44;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final pinned = shrinkOffset > 0 || overlapsContent;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          color: backgroundColor,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Text(
                title,
                style: colors.label.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: pinned ? 13 : 14,
                  color: pinned ? colors.muted : colors.text,
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: -22,
          height: 22,
          child: IgnorePointer(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 140),
              opacity: pinned ? 1.0 : 0.0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      backgroundColor,
                      backgroundColor.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  bool shouldRebuild(covariant _DrawerStickySectionHeader oldDelegate) {
    return title != oldDelegate.title ||
        backgroundColor != oldDelegate.backgroundColor;
  }
}

class _DrawerAction extends StatelessWidget {
  const _DrawerAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: ListTile(
        minTileHeight: 48,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        leading: Icon(icon, size: 21, color: colors.muted),
        title: Text(
          label,
          style: colors.label.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
        onTap: onTap,
      ),
    );
  }
}


class _InlineTurnActions extends ConsumerWidget {
  const _InlineTurnActions({
    required this.actions,
    required this.isDark,
  });

  final List<AgentActionRecord> actions;
  final bool isDark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Hide completed read-only helper lookups (e.g. time checks) so the
    // conversation stays clean and uncluttered.
    final visible = actions.where((a) {
      if (a.isReadOnly && a.status == AgentActionStatus.succeeded) {
        return false;
      }
      return true;
    }).toList(growable: false);

    if (visible.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < visible.length; i++) ...[
          if (i > 0) const SizedBox(height: 6),
          _InlineActionItem(action: visible[i], isDark: isDark),
        ],
      ],
    );
  }
}

class _InlineActionItem extends ConsumerWidget {
  const _InlineActionItem({
    required this.action,
    required this.isDark,
  });

  final AgentActionRecord action;
  final bool isDark;

  bool get _isReminderTool =>
      action.toolName == 'create_reminder' ||
      action.toolName == 'update_reminder' ||
      action.toolName == 'complete_reminder' ||
      action.toolName == 'list_reminders';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textPrimary =
        isDark ? const Color(0xFFE2E8F0) : AppColors.lightTextPrimary;
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : AppColors.lightTextSecondary;

    // Minimal muted status row while running
    if (action.status == AgentActionStatus.running) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 11,
              height: 11,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                color: textSecondary,
              ),
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                action.summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: textSecondary,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Uncontainerized left-rail confirmation prompt matching Velora's minimalism
    if (action.status == AgentActionStatus.awaitingConfirmation &&
        action.confirmationId != null) {
      final confId = action.confirmationId!;
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.only(left: 10, top: 2, bottom: 2),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: AppColors.primary.withValues(alpha: 0.55),
              width: 2,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _isReminderTool
                      ? Icons.notifications_active_outlined
                      : action.toolName == 'end_conversation'
                          ? Icons.call_end_rounded
                          : Icons.alarm_rounded,
                  size: 14,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    action.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            if (action.summary.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                action.summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 7),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () {
                    HapticFeedback.lightImpact();
                    ref
                        .read(sessionProvider.notifier)
                        .confirmPendingAction(confId);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.check_rounded,
                          size: 13,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Confirm',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    ref
                        .read(sessionProvider.notifier)
                        .cancelPendingAction(confId);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Text(
                      'Decline',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    // Uncontainerized inline agent trace row (clean icon + label, no box border)
    final (IconData icon, Color iconColor) = switch (action.status) {
      AgentActionStatus.succeeded => (
          Icons.check_circle_outline_rounded,
          AppColors.success,
        ),
      AgentActionStatus.permissionRequired => (
          Icons.lock_clock_rounded,
          AppColors.primary,
        ),
      AgentActionStatus.failed => (
          Icons.error_outline_rounded,
          AppColors.error,
        ),
      _ => (Icons.close_rounded, textSecondary),
    };

    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13.5, color: iconColor),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              action.summary.isNotEmpty ? action.summary : action.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w400,
                color: action.status == AgentActionStatus.failed
                    ? AppColors.error
                    : textSecondary,
              ),
            ),
          ),
          if (action.status == AgentActionStatus.permissionRequired &&
              action.requiredActionType != null) ...[
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () => ref
                  .read(sessionProvider.notifier)
                  .resolveAgentPermissionAction(action.requiredActionType!),
              child: Text(
                action.requiredActionLabel ?? 'Allow',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
            ),
          ] else if (_isReminderTool &&
              action.status == AgentActionStatus.succeeded) ...[
            const SizedBox(width: 3),
            Icon(
              Icons.chevron_right_rounded,
              size: 13.5,
              color: textSecondary.withValues(alpha: 0.7),
            ),
          ],
        ],
      ),
    );

    if (_isReminderTool && action.status == AgentActionStatus.succeeded) {
      return InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => context.push('/reminders'),
        child: row,
      );
    }
    return row;
  }
}


class _AgentIntroRow extends StatelessWidget {
  const _AgentIntroRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageIcon(icon, selected: true),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: colors.label),
              const SizedBox(height: 2),
              Text(subtitle, style: colors.supporting),
            ],
          ),
        ),
      ],
    );
  }
}


class _ApiKeySetupBanner extends StatelessWidget {
  const _ApiKeySetupBanner({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Icon(
                Icons.key_rounded,
                size: 16,
                color: colors.accent,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Add your Gemini API key to start',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: colors.supporting.copyWith(
                    fontSize: 13,
                    color: colors.text.withValues(alpha: 0.9),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Set up',
                    style: colors.caption.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: colors.accent,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: colors.accent,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
