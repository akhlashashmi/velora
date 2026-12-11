import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../agent/agent_providers.dart';
import '../providers/settings_provider.dart';
import '../services/assistant_service.dart';
import '../theme/app_colors.dart';
import '../widgets/app_page.dart';
import '../widgets/glowing_orb.dart';

class _OnboardingStorySlide {
  final String title;
  final String subtitle;
  final Widget Function(BuildContext context, bool isDark, bool reduceMotion)
      visualBuilder;

  const _OnboardingStorySlide({
    required this.title,
    required this.subtitle,
    required this.visualBuilder,
  });
}

/// Dedicated full-screen onboarding experience introducing Velora's core
/// persona conversations, customization, optional agent actions, default
/// assistant capability, and guided permission setup.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen>
    with WidgetsBindingObserver {
  static const int _totalPages = 7; // 4 story slides + Agent Choice + Setup + API Key
  static const int _choicePageIndex = 4;
  static const int _setupPageIndex = 5;
  static const int _apiKeyPageIndex = 6;

  late final PageController _pageController;
  late final TextEditingController _apiKeyController;
  int _currentPage = 0;

  bool _micGranted = false;
  bool _notificationsGranted = false;
  bool _exactAlarmsGranted = false;
  bool _isDefaultAssistant = false;
  bool _busyPermission = false;
  bool _obscureApiKey = true;
  bool _savingApiKey = false;
  bool _acceptedPrivacy = false;
  bool _highlightPrivacyWarning = false;

  static final List<_OnboardingStorySlide> _storySlides = [
    _OnboardingStorySlide(
      title: 'Talk Naturally.\nInterrupt Anytime.',
      subtitle:
          'Have live, human-like voice conversations—cut in whenever you want, or switch to text seamlessly.',
      visualBuilder: (context, isDark, reduceMotion) =>
          _LiveVoiceVisual(isDark: isDark, reduceMotion: reduceMotion),
    ),
    _OnboardingStorySlide(
      title: 'Customize Who\nYou Talk To.',
      subtitle:
          'Pick a persona or create your own—shape their role, personality, language, and studio voice.',
      visualBuilder: (context, isDark, reduceMotion) =>
          _PersonaMorphVisual(isDark: isDark, reduceMotion: reduceMotion),
    ),
    _OnboardingStorySlide(
      title: 'Actions, Not\nJust Answers.',
      subtitle:
          'Let Velora set timed reminders, alarms, track tasks, and search the web—always asking before acting.',
      visualBuilder: (context, isDark, reduceMotion) =>
          _AgenticActionsVisual(isDark: isDark, reduceMotion: reduceMotion),
    ),
    _OnboardingStorySlide(
      title: 'Your System\nAssistant.',
      subtitle:
          'Set Velora as your default Android assistant to summon it from your power button over any app.',
      visualBuilder: (context, isDark, reduceMotion) =>
          _SystemAssistantVisual(isDark: isDark, reduceMotion: reduceMotion),
    ),
  ];

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android && Platform.isAndroid;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pageController = PageController();
    _apiKeyController = TextEditingController(
      text: ref.read(apiKeyProvider) ?? '',
    );
    _apiKeyController.addListener(() {
      if (mounted) setState(() {});
    });
    unawaited(_refreshStatuses());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshStatuses());
    }
  }

  Future<void> _refreshStatuses() async {
    if (!_isAndroid) {
      if (!mounted) return;
      setState(() {
        _micGranted = true;
        _notificationsGranted = true;
        _exactAlarmsGranted = true;
        _isDefaultAssistant = false;
      });
      return;
    }

    try {
      final assistant = await AssistantService.getStatus();
      final toolPerms = await ref
          .read(permissionCoordinatorProvider)
          .getStatus();
      final micStatus = await Permission.microphone.status;
      if (!mounted) return;
      setState(() {
        _micGranted = assistant.microphoneGranted || micStatus.isGranted;
        _notificationsGranted =
            assistant.notificationsEnabled || toolPerms.notificationsGranted;
        _exactAlarmsGranted = toolPerms.exactAlarmsGranted;
        _isDefaultAssistant = assistant.isDefaultAssistant;
      });
      ref.invalidate(toolPermissionStatusProvider);
    } catch (_) {}
  }

  Future<void> _selectAgentMode(bool enabled) async {
    HapticFeedback.selectionClick();
    await ref.read(settingsProvider.notifier).setAgentToolsEnabled(enabled);
  }

  Future<void> _requestMicrophone() async {
    if (_busyPermission) return;
    setState(() => _busyPermission = true);
    try {
      HapticFeedback.lightImpact();
      final status = await Permission.microphone.request();
      if (!status.isGranted && _isAndroid) {
        await AssistantService.requestMicrophonePermission();
      }
      await _refreshStatuses();
    } finally {
      if (mounted) setState(() => _busyPermission = false);
    }
  }

  Future<void> _requestNotifications() async {
    if (_busyPermission) return;
    setState(() => _busyPermission = true);
    try {
      HapticFeedback.lightImpact();
      await ref
          .read(permissionCoordinatorProvider)
          .requestNotificationPermission();
      await _refreshStatuses();
    } finally {
      if (mounted) setState(() => _busyPermission = false);
    }
  }

  Future<void> _requestExactAlarms() async {
    if (_busyPermission) return;
    setState(() => _busyPermission = true);
    try {
      HapticFeedback.lightImpact();
      await ref
          .read(permissionCoordinatorProvider)
          .requestExactAlarmPermission();
      await _refreshStatuses();
    } finally {
      if (mounted) setState(() => _busyPermission = false);
    }
  }

  Future<void> _requestDefaultAssistant() async {
    if (_busyPermission) return;
    setState(() => _busyPermission = true);
    try {
      HapticFeedback.lightImpact();
      final granted = await AssistantService.requestDefaultAssistant();
      if (!granted) {
        await AssistantService.openAssistantSettings();
      }
      await _refreshStatuses();
    } finally {
      if (mounted) setState(() => _busyPermission = false);
    }
  }

  Future<void> _openAiStudio() async {
    HapticFeedback.selectionClick();
    final url = Uri.parse('https://aistudio.google.com/apikey');
    await launchUrl(url, mode: LaunchMode.externalApplication);
  }

  Future<void> _openPrivacyPolicy(PageColors colors) async {
    HapticFeedback.selectionClick();
    final url = Uri.parse('https://veloraai-app.web.app/privacy');
    final launched = await launchUrl(url, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      _showPrivacyDetails(colors);
    }
  }

  void _showPrivacyDetails(PageColors colors) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: colors.border),
        ),
        title: Text('Privacy & data', style: colors.heading),
        content: Text(
          'Your Gemini API key is stored locally in secure device storage. '
          'Conversations, personas, and reminders stay on this device.\n\n'
          'Voice audio and text are sent directly to Google Gemini using your '
          'own key—Velora runs no intermediary server.',
          style: colors.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  Future<void> _completeWithApiKey() async {
    if (!_acceptedPrivacy) {
      HapticFeedback.lightImpact();
      setState(() => _highlightPrivacyWarning = true);
      return;
    }
    if (_savingApiKey) return;
    setState(() => _savingApiKey = true);
    try {
      HapticFeedback.lightImpact();
      final key = _apiKeyController.text.trim();
      if (key.isNotEmpty) {
        await ref.read(settingsProvider.notifier).updateApiKey(key);
      }
      await ref.read(settingsProvider.notifier).markOnboardingSeen();
      if (!mounted) return;
      context.go('/home');
    } finally {
      if (mounted) setState(() => _savingApiKey = false);
    }
  }

  void _goToPage(int index) {
    FocusScope.of(context).unfocus();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    _pageController.animateToPage(
      index.clamp(0, _totalPages - 1),
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
  }

  void _handlePrimaryCta(bool agentEnabled) {
    if (_currentPage < _setupPageIndex) {
      HapticFeedback.selectionClick();
      _goToPage(_currentPage + 1);
      return;
    }

    if (_currentPage == _setupPageIndex) {
      if (_isAndroid) {
        if (!_micGranted) {
          unawaited(_requestMicrophone());
          return;
        }
        if (!_notificationsGranted) {
          unawaited(_requestNotifications());
          return;
        }
        if (agentEnabled && !_exactAlarmsGranted) {
          unawaited(_requestExactAlarms());
          return;
        }
      }
      HapticFeedback.selectionClick();
      _goToPage(_apiKeyPageIndex);
      return;
    }

    unawaited(_completeWithApiKey());
  }

  String _primaryCtaLabel(bool agentEnabled) {
    if (_currentPage < _choicePageIndex) return 'Next';
    if (_currentPage == _choicePageIndex) return 'Continue to Setup';
    if (_currentPage == _setupPageIndex) {
      if (_isAndroid) {
        if (!_micGranted) return 'Allow Microphone';
        if (!_notificationsGranted) return 'Allow Notifications';
        if (agentEnabled && !_exactAlarmsGranted) return 'Allow Exact Alarms';
      }
      return 'Continue';
    }
    final hasEnteredKey = _apiKeyController.text.trim().isNotEmpty;
    return hasEnteredKey ? 'Save & Start Talking' : 'Finish Setup';
  }

  bool _allRequiredPermissionsReady(bool agentEnabled) {
    if (!_isAndroid) return true;
    if (!_micGranted || !_notificationsGranted) return false;
    if (agentEnabled && !_exactAlarmsGranted) return false;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final isDark = colors.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final agentEnabled = ref.watch(agentToolsEnabledProvider);
    final isSetupPage = _currentPage == _setupPageIndex;
    final allReady = _allRequiredPermissionsReady(agentEnabled);
    final ctaLabel = _primaryCtaLabel(agentEnabled);

    return Scaffold(
      backgroundColor: colors.background,
      body: Stack(
        children: [
          const PageGlow(),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  children: [
                    // Top bar: Back + step counter + Skip
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 40,
                            height: 40,
                            child: _currentPage > 0
                                ? IconButton(
                                    onPressed: () {
                                      HapticFeedback.selectionClick();
                                      _goToPage(_currentPage - 1);
                                    },
                                    icon: Icon(
                                      Icons.arrow_back_rounded,
                                      size: 20,
                                      color: colors.muted,
                                    ),
                                    tooltip: 'Back',
                                  )
                                : null,
                          ),
                          Expanded(
                            child: Center(
                              child: Text(
                                '${_currentPage + 1} / $_totalPages',
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.6,
                                  color: colors.muted,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 40, height: 40),
                        ],
                      ),
                    ),

                    // Main PageView
                    Expanded(
                      child: PageView.builder(
                        controller: _pageController,
                        physics: const ClampingScrollPhysics(),
                        itemCount: _totalPages,
                        onPageChanged: (index) {
                          setState(() => _currentPage = index);
                          if (index == _setupPageIndex) {
                            unawaited(_refreshStatuses());
                          }
                        },
                        itemBuilder: (context, index) {
                          if (index < _storySlides.length) {
                            return _buildStoryPage(
                              context,
                              index,
                              _storySlides[index],
                              colors,
                              isDark,
                              reduceMotion,
                            );
                          }
                          if (index == _choicePageIndex) {
                            return _buildAgentChoicePage(colors, agentEnabled);
                          }
                          if (index == _setupPageIndex) {
                            return _buildSetupChecklistPage(
                              colors,
                              agentEnabled,
                            );
                          }
                          return _buildApiKeyPage(colors);
                        },
                      ),
                    ),

                    // Bottom progress dots + smart CTA
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 22),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedBuilder(
                            animation: _pageController,
                            builder: (context, _) {
                              final page =
                                  _pageController.hasClients &&
                                      _pageController
                                          .position
                                          .haveDimensions
                                  ? (_pageController.page ??
                                        _currentPage.toDouble())
                                  : _currentPage.toDouble();

                              return Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: List.generate(_totalPages, (index) {
                                  final t = (1.0 - (page - index).abs())
                                      .clamp(0.0, 1.0);
                                  final width = lerpDouble(6.5, 24.0, t)!;
                                  final color = Color.lerp(
                                    colors.muted.withValues(alpha: 0.28),
                                    colors.accent,
                                    t,
                                  )!;

                                  return Container(
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 3.5,
                                    ),
                                    width: width,
                                    height: 6.5,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(999),
                                      color: color,
                                    ),
                                  );
                                }),
                              );
                            },
                          ),
                          const SizedBox(height: 20),
                          SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: FilledButton(
                              key: const ValueKey('onboarding-next'),
                              onPressed: (_busyPermission || _savingApiKey)
                                  ? null
                                  : () => _handlePrimaryCta(agentEnabled),
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF4F46E5),
                                foregroundColor: Colors.white,
                                disabledBackgroundColor: const Color(
                                  0xFF4F46E5,
                                ).withValues(alpha: 0.55),
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 13,
                                ),
                                textStyle: GoogleFonts.inter(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              child: (_busyPermission || _savingApiKey)
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 200,
                                      ),
                                      child: Text(
                                        ctaLabel,
                                        key: ValueKey<String>(ctaLabel),
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                            ),
                          ),
                          AnimatedSize(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            child: isSetupPage && !allReady
                                ? Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: TextButton(
                                      key: const ValueKey(
                                        'onboarding-continue-later',
                                      ),
                                      onPressed: () =>
                                          _goToPage(_apiKeyPageIndex),
                                      style: TextButton.styleFrom(
                                        foregroundColor: colors.muted,
                                        shape: const StadiumBorder(),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 16,
                                          vertical: 8,
                                        ),
                                        textStyle: GoogleFonts.inter(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      child: const Text('Continue for now'),
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStoryPage(
    BuildContext context,
    int index,
    _OnboardingStorySlide page,
    PageColors colors,
    bool isDark,
    bool reduceMotion,
  ) {
    return AnimatedBuilder(
      animation: _pageController,
      builder: (context, child) {
        final currentPage =
            _pageController.hasClients &&
                _pageController.position.haveDimensions
            ? (_pageController.page ?? _currentPage.toDouble())
            : _currentPage.toDouble();
        final delta = (index - currentPage).clamp(-1.0, 1.0);
        final progress = 1.0 - delta.abs();
        final opacity = reduceMotion
            ? 1.0
            : (0.35 + 0.65 * progress).clamp(0.0, 1.0);
        final scale = reduceMotion ? 1.0 : 0.94 + (0.06 * progress);

        return Opacity(
          opacity: opacity,
          child: Transform.scale(scale: scale, child: child),
        );
      },
      child: Center(
        child: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 205,
                child: Center(
                  child: page.visualBuilder(context, isDark, reduceMotion),
                ),
              ),
              const SizedBox(height: 32),
              Text(
                page.title,
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                  fontSize: 27,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.6,
                  height: 1.18,
                  color: colors.text,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                page.subtitle,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 15,
                  height: 1.55,
                  color: colors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAgentChoicePage(PageColors colors, bool agentEnabled) {
    return Center(
      child: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.accentSurface,
                  border: Border.all(
                    color: colors.accent.withValues(alpha: 0.35),
                  ),
                ),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  size: 22,
                  color: colors.accent,
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Let Velora take actions?',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
                color: colors.text,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Your choice. You can change this anytime in Settings.',
              textAlign: TextAlign.center,
              style: colors.supporting.copyWith(fontSize: 14),
            ),
            const SizedBox(height: 24),
            Material(
              color: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: colors.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ModeChoiceRow(
                    selected: agentEnabled,
                    title: 'Agent Actions',
                    badge: 'Recommended',
                    subtitle:
                        'Set reminders, alarms, track tasks, and search the web—always asking first.',
                    onTap: () => _selectAgentMode(true),
                  ),
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: 18,
                    endIndent: 18,
                    color: colors.border.withValues(alpha: 0.55),
                  ),
                  _ModeChoiceRow(
                    selected: !agentEnabled,
                    title: 'Voice & Chat Only',
                    subtitle:
                        'Pure persona voice and text chats with zero device actions or web tools.',
                    onTap: () => _selectAgentMode(false),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSetupChecklistPage(PageColors colors, bool agentEnabled) {
    final rows = <Widget>[
      _PermissionSetupRow(
        title: 'Microphone',
        subtitle:
            'Lets Velora hear your voice during live voice conversations.',
        granted: _micGranted,
        grantedLabel: 'Granted',
        actionLabel: 'Allow',
        onTap: _micGranted ? null : _requestMicrophone,
      ),
      _PermissionSetupRow(
        title: 'Notifications',
        subtitle:
            'Keeps live calls active and alerts you when reminders fire.',
        granted: _notificationsGranted,
        grantedLabel: 'Granted',
        actionLabel: 'Allow',
        onTap: _notificationsGranted ? null : _requestNotifications,
      ),
      if (agentEnabled)
        _PermissionSetupRow(
          title: 'Alarms & reminders',
          subtitle:
              'Lets timed reminders trigger reliably on the exact minute.',
          granted: _exactAlarmsGranted,
          grantedLabel: 'Granted',
          actionLabel: 'Allow',
          onTap: _exactAlarmsGranted ? null : _requestExactAlarms,
        ),
      if (_isAndroid)
        _PermissionSetupRow(
          title: 'Default assistant',
          badge: 'Optional',
          subtitle:
              'Long-press your power button to summon Velora over any app.',
          granted: _isDefaultAssistant,
          grantedLabel: 'Active',
          actionLabel: 'Set up',
          onTap: _isDefaultAssistant ? null : _requestDefaultAssistant,
        ),
    ];

    return Center(
      child: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Quick Setup',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
                color: colors.text,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              agentEnabled
                  ? 'Grant these permissions so voice calls and reminders work smoothly.'
                  : 'Grant these permissions so live voice calls work smoothly.',
              textAlign: TextAlign.center,
              style: colors.supporting.copyWith(fontSize: 14),
            ),
            const SizedBox(height: 22),
            Material(
              color: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: colors.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < rows.length; i++) ...[
                    rows[i],
                    if (i < rows.length - 1)
                      Divider(
                        height: 1,
                        thickness: 1,
                        indent: 18,
                        endIndent: 18,
                        color: colors.border.withValues(alpha: 0.55),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildApiKeyPage(PageColors colors) {
    return Center(
      child: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.accentSurface,
                  border: Border.all(
                    color: colors.accent.withValues(alpha: 0.35),
                  ),
                ),
                child: Icon(
                  Icons.key_rounded,
                  size: 22,
                  color: colors.accent,
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Connect Gemini',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
                color: colors.text,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Velora talks directly to Google Gemini using your own free key—no subscription or middleman server.',
              textAlign: TextAlign.center,
              style: colors.supporting.copyWith(fontSize: 13.8),
            ),
            const SizedBox(height: 22),
            Material(
              color: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: colors.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                    child: TextField(
                      controller: _apiKeyController,
                      obscureText: _obscureApiKey,
                      autocorrect: false,
                      enableSuggestions: false,
                      style: colors.body,
                      decoration: InputDecoration(
                        hintText: 'Paste your Gemini API key (optional now)',
                        hintStyle: colors.supporting.copyWith(fontSize: 13.5),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 12,
                        ),
                        suffixIcon: IconButton(
                          tooltip: _obscureApiKey ? 'Show key' : 'Hide key',
                          icon: Icon(
                            _obscureApiKey
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 19,
                            color: colors.muted,
                          ),
                          onPressed: () => setState(
                            () => _obscureApiKey = !_obscureApiKey,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: 16,
                    endIndent: 16,
                    color: colors.border.withValues(alpha: 0.55),
                  ),
                  InkWell(
                    onTap: _openAiStudio,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Get a free API key',
                                  style: colors.label.copyWith(
                                    fontSize: 14,
                                    color: colors.accent,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Opens Google AI Studio in your browser.',
                                  style: colors.supporting.copyWith(
                                    fontSize: 12.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.open_in_new_rounded,
                            size: 17,
                            color: colors.accent,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Material(
              color: _highlightPrivacyWarning && !_acceptedPrivacy
                  ? colors.danger.withValues(alpha: 0.08)
                  : colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: _highlightPrivacyWarning && !_acceptedPrivacy
                      ? colors.danger.withValues(alpha: 0.6)
                      : colors.border,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _acceptedPrivacy = !_acceptedPrivacy;
                    if (_acceptedPrivacy) _highlightPrivacyWarning = false;
                  });
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(
                          _acceptedPrivacy
                              ? Icons.check_box_rounded
                              : Icons.check_box_outline_blank_rounded,
                          size: 20,
                          color: _acceptedPrivacy
                              ? colors.accent
                              : (_highlightPrivacyWarning
                                    ? colors.danger
                                    : colors.muted),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'I understand voice and text go directly to Google Gemini using my key, and my data stays on this device.',
                          style: colors.supporting.copyWith(
                            fontSize: 12.3,
                            height: 1.4,
                            color: colors.text.withValues(alpha: 0.88),
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => _openPrivacyPolicy(colors),
                        style: TextButton.styleFrom(
                          foregroundColor: colors.accent,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          minimumSize: const Size(0, 30),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          textStyle: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        child: const Text('Policy'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeChoiceRow extends StatelessWidget {
  const _ModeChoiceRow({
    required this.selected,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badge,
  });

  final bool selected;
  final String title;
  final String subtitle;
  final String? badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return InkWell(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        color: selected
            ? colors.accentSurface.withValues(alpha: 0.65)
            : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: colors.label.copyWith(fontSize: 15),
                        ),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            badge!,
                            style: colors.caption.copyWith(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: colors.accent,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    subtitle,
                    maxLines: 2,
                    style: colors.supporting.copyWith(
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 22,
              color: selected
                  ? colors.accent
                  : colors.muted.withValues(alpha: 0.45),
            ),
          ],
        ),
      ),
    );
  }
}

class _PermissionSetupRow extends StatelessWidget {
  const _PermissionSetupRow({
    required this.title,
    required this.subtitle,
    required this.granted,
    required this.grantedLabel,
    required this.actionLabel,
    required this.onTap,
    this.badge,
  });

  final String title;
  final String subtitle;
  final String? badge;
  final bool granted;
  final String grantedLabel;
  final String actionLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: colors.label.copyWith(fontSize: 14.5),
                        ),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 7),
                        Text(
                          badge!,
                          style: colors.caption.copyWith(
                            fontSize: 11,
                            color: colors.muted,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 2,
                    style: colors.supporting.copyWith(
                      fontSize: 12.6,
                      height: 1.38,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            if (granted)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    size: 16,
                    color: AppColors.success,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    grantedLabel,
                    style: colors.caption.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.success,
                    ),
                  ),
                ],
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: colors.accentSurface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: colors.accent.withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  actionLabel,
                  style: colors.caption.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.accent,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Page 1 Visual: Living GlowingOrb framed by subtle acoustic rings.
class _LiveVoiceVisual extends StatefulWidget {
  final bool isDark;
  final bool reduceMotion;

  const _LiveVoiceVisual({required this.isDark, required this.reduceMotion});

  @override
  State<_LiveVoiceVisual> createState() => _LiveVoiceVisualState();
}

class _LiveVoiceVisualState extends State<_LiveVoiceVisual>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    if (!widget.reduceMotion) {
      _pulse.repeat();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 200,
      height: 200,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: _pulse,
            builder: (context, _) {
              final t = _pulse.value;
              return Stack(
                alignment: Alignment.center,
                children: [
                  _ring(148 + (t * 40), (1 - t) * 0.28),
                  _ring(
                    148 + (((t + 0.5) % 1.0) * 40),
                    (1 - ((t + 0.5) % 1.0)) * 0.22,
                  ),
                ],
              );
            },
          ),
          const GlowingOrb(
            size: 132,
            isSpeaking: true,
            isAnimating: true,
          ),
        ],
      ),
    );
  }

  Widget _ring(double size, double opacity) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: AppColors.primary.withValues(alpha: opacity),
          width: 1.5,
        ),
      ),
    );
  }
}

/// Page 2 Visual: Minimalist orbital infographic representing custom AI minds.
class _PersonaMorphVisual extends StatefulWidget {
  final bool isDark;
  final bool reduceMotion;

  const _PersonaMorphVisual({
    required this.isDark,
    required this.reduceMotion,
  });

  @override
  State<_PersonaMorphVisual> createState() => _PersonaMorphVisualState();
}

class _PersonaMorphVisualState extends State<_PersonaMorphVisual>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  static const _orbitIcons = [
    Icons.psychology_rounded,
    Icons.school_rounded,
    Icons.work_rounded,
    Icons.chat_bubble_rounded,
  ];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 9000),
    );
    if (!widget.reduceMotion) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ringColor = widget.isDark
        ? Colors.white.withValues(alpha: 0.10)
        : const Color(0xFFCBD5E1);
    final nodeBg = widget.isDark ? const Color(0xFF15192B) : Colors.white;
    final nodeIconColor = widget.isDark
        ? const Color(0xFFA5B4FC)
        : AppColors.primaryDark;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final baseAngle = widget.reduceMotion
            ? 0.4
            : _controller.value * 2 * math.pi;

        return SizedBox(
          width: 196,
          height: 196,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Outer & inner orbital rings
              Container(
                width: 164,
                height: 164,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: ringColor, width: 1.2),
                ),
              ),
              Container(
                width: 108,
                height: 108,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.25),
                    width: 1.2,
                  ),
                ),
              ),

              // Central AI Architect core
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: AppColors.primaryGradient,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.42),
                      blurRadius: 22,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),

              // Orbiting persona nodes
              for (int i = 0; i < _orbitIcons.length; i++)
                Transform.translate(
                  offset: Offset(
                    math.cos(baseAngle + (i * math.pi / 2)) * 78,
                    math.sin(baseAngle + (i * math.pi / 2)) * 78,
                  ),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: nodeBg,
                      border: Border.all(color: ringColor, width: 1.2),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: widget.isDark ? 0.35 : 0.08,
                          ),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Icon(
                      _orbitIcons[i],
                      size: 17,
                      color: nodeIconColor,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Page 3 Visual: Animated harmonic voice waveform + voice/language tags.
class _VoiceSpectrumVisual extends StatefulWidget {
  final bool isDark;
  final bool reduceMotion;

  const _VoiceSpectrumVisual({
    required this.isDark,
    required this.reduceMotion,
  });

  @override
  State<_VoiceSpectrumVisual> createState() => _VoiceSpectrumVisualState();
}

class _VoiceSpectrumVisualState extends State<_VoiceSpectrumVisual>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    if (!widget.reduceMotion) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const barCount = 15;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final phase = _controller.value * 2 * math.pi;
            return Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: List.generate(barCount, (i) {
                final centerWeight =
                    1.0 - ((i - (barCount - 1) / 2).abs() / (barCount / 2));
                final wave = widget.reduceMotion
                    ? 0.55
                    : 0.45 + 0.55 * ((math.sin(phase + i * 0.65) + 1) / 2);
                final height = 18.0 + (64.0 * centerWeight * wave);
                final color = Color.lerp(
                  AppColors.primary,
                  AppColors.accent,
                  i / (barCount - 1),
                )!;
                return Container(
                  width: 5.5,
                  height: height,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(999),
                  ),
                );
              }),
            );
          },
        ),
        const SizedBox(height: 24),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            _MiniTag(label: 'Puck · Upbeat', isDark: widget.isDark),
            _MiniTag(label: 'EN · اردو', isDark: widget.isDark),
          ],
        ),
      ],
    );
  }
}

class _MiniTag extends StatelessWidget {
  final String label;
  final bool isDark;

  const _MiniTag({required this.label, required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF171B2E) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.09)
              : const Color(0xFFE2E8F0),
        ),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: isDark ? const Color(0xFFCBD5E1) : AppColors.lightTextPrimary,
        ),
      ),
    );
  }
}

/// Page 4 Visual: Minimal device-edge power-button summon halo.
class _SystemAssistantVisual extends StatefulWidget {
  final bool isDark;
  final bool reduceMotion;

  const _SystemAssistantVisual({
    required this.isDark,
    required this.reduceMotion,
  });

  @override
  State<_SystemAssistantVisual> createState() => _SystemAssistantVisualState();
}

class _SystemAssistantVisualState extends State<_SystemAssistantVisual>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    if (!widget.reduceMotion) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final glow = widget.reduceMotion ? 0.6 : 0.35 + (_controller.value * 0.5);
        return SizedBox(
          width: 190,
          height: 170,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 96,
                height: 158,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  color: widget.isDark
                      ? const Color(0xFF121626)
                      : const Color(0xFFF8FAFC),
                  border: Border.all(
                    color: widget.isDark
                        ? Colors.white.withValues(alpha: 0.16)
                        : const Color(0xFFCBD5E1),
                    width: 1.5,
                  ),
                ),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        colors: AppColors.orbGradient,
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: glow),
                          blurRadius: 22,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.graphic_eq_rounded,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 41,
                top: 48,
                child: Container(
                  width: 4.5,
                  height: 28,
                  decoration: BoxDecoration(
                    gradient: AppColors.primaryGradient,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.accent.withValues(alpha: glow),
                        blurRadius: 12,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}


/// Page 4 Visual: Clean floating agentic capability cards with confirmation pill.
class _AgenticActionsVisual extends StatefulWidget {
  final bool isDark;
  final bool reduceMotion;

  const _AgenticActionsVisual({
    required this.isDark,
    required this.reduceMotion,
  });

  @override
  State<_AgenticActionsVisual> createState() => _AgenticActionsVisualState();
}

class _AgenticActionsVisualState extends State<_AgenticActionsVisual>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    );
    if (!widget.reduceMotion) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cardBg = widget.isDark
        ? const Color(0xFF141828)
        : Colors.white;
    final borderColor = widget.isDark
        ? Colors.white.withValues(alpha: 0.10)
        : const Color(0xFFE2E8F0);
    final textColor = widget.isDark
        ? Colors.white
        : AppColors.lightTextPrimary;
    final subColor = widget.isDark
        ? const Color(0xFF94A3B8)
        : AppColors.lightTextSecondary;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final floatOffset = widget.reduceMotion ? 0.0 : (_controller.value - 0.5) * 6.0;
        return Transform.translate(
          offset: Offset(0, floatOffset),
          child: SizedBox(
            width: 268,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _actionChip(
                  icon: Icons.alarm_rounded,
                  title: 'Set alarm · 7:00 AM',
                  badge: 'Confirm',
                  cardBg: cardBg,
                  borderColor: AppColors.primary.withValues(alpha: 0.42),
                  textColor: textColor,
                  subColor: subColor,
                  highlighted: true,
                ),
                const SizedBox(height: 10),
                _actionChip(
                  icon: Icons.notifications_active_rounded,
                  title: 'Remind me · Call Mom',
                  badge: 'Saved',
                  cardBg: cardBg,
                  borderColor: borderColor,
                  textColor: textColor,
                  subColor: subColor,
                  highlighted: false,
                ),
                const SizedBox(height: 10),
                _actionChip(
                  icon: Icons.travel_explore_rounded,
                  title: 'Live web search',
                  badge: 'Ready',
                  cardBg: cardBg,
                  borderColor: borderColor,
                  textColor: textColor,
                  subColor: subColor,
                  highlighted: false,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _actionChip({
    required IconData icon,
    required String title,
    required String badge,
    required Color cardBg,
    required Color borderColor,
    required Color textColor,
    required Color subColor,
    required bool highlighted,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: (highlighted ? AppColors.primary : Colors.black).withValues(
              alpha: widget.isDark ? (highlighted ? 0.18 : 0.25) : 0.08,
            ),
            blurRadius: highlighted ? 16 : 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: highlighted
                  ? AppColors.primary.withValues(alpha: 0.18)
                  : subColor.withValues(alpha: 0.12),
            ),
            child: Icon(
              icon,
              size: 16,
              color: highlighted ? AppColors.primary : subColor,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: highlighted
                  ? AppColors.primary
                  : subColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              badge,
              style: GoogleFonts.inter(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: highlighted ? Colors.white : subColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
