import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../providers/settings_provider.dart';
import '../theme/app_colors.dart';
import '../widgets/app_page.dart';
import '../widgets/glowing_orb.dart';

class _OnboardingPageData {
  final String title;
  final String subtitle;
  final Widget Function(BuildContext context, bool isDark, bool reduceMotion)
  visualBuilder;

  const _OnboardingPageData({
    required this.title,
    required this.subtitle,
    required this.visualBuilder,
  });
}

/// Dedicated full-screen onboarding experience introducing Velora's core ideas.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  late final PageController _pageController;
  int _currentPage = 0;

  static final List<_OnboardingPageData> _pages = [
    _OnboardingPageData(
      title: 'Live. Interruptible. Real.',
      subtitle:
          'Speak naturally and cut in anytime—or switch seamlessly to text.',
      visualBuilder: (context, isDark, reduceMotion) =>
          _LiveVoiceVisual(isDark: isDark, reduceMotion: reduceMotion),
    ),
    _OnboardingPageData(
      title: 'Any Mind You Imagine.',
      subtitle:
          'Pick a persona or describe one—Velora crafts its rules and voice.',
      visualBuilder: (context, isDark, reduceMotion) =>
          _PersonaMorphVisual(isDark: isDark, reduceMotion: reduceMotion),
    ),
    _OnboardingPageData(
      title: '30 Voices. Any Language.',
      subtitle:
          'Match every mood with distinct studio voices across languages.',
      visualBuilder: (context, isDark, reduceMotion) =>
          _VoiceSpectrumVisual(isDark: isDark, reduceMotion: reduceMotion),
    ),
    _OnboardingPageData(
      title: 'Your System Assistant.',
      subtitle:
          'Summon Velora from your power button—private, fast, and yours.',
      visualBuilder: (context, isDark, reduceMotion) =>
          _SystemAssistantVisual(isDark: isDark, reduceMotion: reduceMotion),
    ),
  ];

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _complete({bool openApiKey = false}) async {
    HapticFeedback.lightImpact();
    await ref.read(settingsProvider.notifier).markOnboardingSeen();
    if (!mounted) return;
    context.go('/home');
    if (openApiKey) {
      context.push('/settings/api-key');
    }
  }

  void _nextPage() {
    HapticFeedback.selectionClick();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_currentPage < _pages.length - 1) {
      _pageController.animateToPage(
        _currentPage + 1,
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 440),
        curve: Curves.easeOutQuart,
      );
    } else {
      _complete();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final hasApiKey = (ref.watch(apiKeyProvider) ?? '').trim().isNotEmpty;
    final isLastPage = _currentPage == _pages.length - 1;

    final bgColor = isDark
        ? const Color(0xFF040407)
        : AppColors.lightBackground;
    final titleColor = isDark ? Colors.white : AppColors.lightTextPrimary;
    final mutedColor = isDark
        ? const Color(0xFF94A3B8)
        : AppColors.lightTextSecondary;

    return Scaffold(
      backgroundColor: bgColor,
      body: Stack(
        children: [
          const PageGlow(),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  children: [
                    // Top bar: step counter + Skip
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 14, 16, 0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${_currentPage + 1} / ${_pages.length}',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.6,
                              color: mutedColor,
                            ),
                          ),
                          TextButton(
                            key: const ValueKey('onboarding-skip'),
                            onPressed: () => _complete(),
                            style: TextButton.styleFrom(
                              foregroundColor: mutedColor,
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              textStyle: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            child: const Text('Skip'),
                          ),
                        ],
                      ),
                    ),

                    // Full-height PageView
                    Expanded(
                      child: PageView.builder(
                        controller: _pageController,
                        physics: const BouncingScrollPhysics(),
                        itemCount: _pages.length,
                        onPageChanged: (index) {
                          setState(() => _currentPage = index);
                        },
                        itemBuilder: (context, index) {
                          final page = _pages[index];
                          return AnimatedBuilder(
                            animation: _pageController,
                            builder: (context, child) {
                              final currentPage =
                                  _pageController.hasClients &&
                                      _pageController
                                          .position
                                          .haveDimensions
                                  ? (_pageController.page ??
                                        _currentPage.toDouble())
                                  : _currentPage.toDouble();
                              final delta = (index - currentPage).clamp(
                                -1.0,
                                1.0,
                              );
                              final progress = 1.0 - delta.abs();
                              final opacity = reduceMotion
                                  ? 1.0
                                  : (0.35 + 0.65 * progress).clamp(0.0, 1.0);
                              final scale = reduceMotion
                                  ? 1.0
                                  : 0.94 + (0.06 * progress);

                              return Opacity(
                                opacity: opacity,
                                child: Transform.scale(
                                  scale: scale,
                                  child: child,
                                ),
                              );
                            },
                            child: Center(
                              child: SingleChildScrollView(
                                physics: const BouncingScrollPhysics(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 32,
                                  vertical: 16,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      height: 210,
                                      child: Center(
                                        child: page.visualBuilder(
                                          context,
                                          isDark,
                                          reduceMotion,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 36),
                                    Text(
                                      page.title,
                                      textAlign: TextAlign.center,
                                      style: GoogleFonts.poppins(
                                        fontSize: 28,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.6,
                                        height: 1.18,
                                        color: titleColor,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    Text(
                                      page.subtitle,
                                      textAlign: TextAlign.center,
                                      style: GoogleFonts.inter(
                                        fontSize: 15.5,
                                        height: 1.55,
                                        color: mutedColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),

                    // Bottom indicators + properly rounded pill CTA
                    Padding(
                      padding: const EdgeInsets.fromLTRB(28, 8, 28, 28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedBuilder(
                            animation: _pageController,
                            builder: (context, _) {
                              final currentPage =
                                  _pageController.hasClients &&
                                      _pageController
                                          .position
                                          .haveDimensions
                                  ? (_pageController.page ??
                                        _currentPage.toDouble())
                                  : _currentPage.toDouble();

                              return Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: List.generate(_pages.length, (index) {
                                  final t = (1.0 - (currentPage - index).abs())
                                      .clamp(0.0, 1.0);
                                  final width = lerpDouble(7.0, 26.0, t)!;
                                  final color = Color.lerp(
                                    mutedColor.withValues(alpha: 0.28),
                                    AppColors.primary,
                                    t,
                                  )!;

                                  return Container(
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    width: width,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(999),
                                      color: color,
                                    ),
                                  );
                                }),
                              );
                            },
                          ),
                          const SizedBox(height: 24),
                          SizedBox(
                            width: double.infinity,
                            height: 54,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: AppColors.primaryGradient,
                                borderRadius: BorderRadius.circular(999),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primary.withValues(
                                      alpha: 0.35,
                                    ),
                                    blurRadius: 18,
                                    offset: const Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  key: const ValueKey('onboarding-next'),
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: _nextPage,
                                  child: Center(
                                    child: AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 220,
                                      ),
                                      switchInCurve: Curves.easeOutCubic,
                                      switchOutCurve: Curves.easeInCubic,
                                      child: Text(
                                        isLastPage ? 'Start Talking' : 'Next',
                                        key: ValueKey<bool>(isLastPage),
                                        style: GoogleFonts.inter(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          AnimatedSize(
                            duration: const Duration(milliseconds: 260),
                            curve: Curves.easeOutCubic,
                            child: (isLastPage && !hasApiKey)
                                ? Padding(
                                    padding: const EdgeInsets.only(top: 10),
                                    child: TextButton(
                                      key: const ValueKey(
                                        'onboarding-setup-key',
                                      ),
                                      onPressed: () =>
                                          _complete(openApiKey: true),
                                      style: TextButton.styleFrom(
                                        foregroundColor: isDark
                                            ? const Color(0xFFA5B4FC)
                                            : AppColors.primaryDark,
                                        shape: const StadiumBorder(),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 16,
                                          vertical: 8,
                                        ),
                                        textStyle: GoogleFonts.inter(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      child: const Text(
                                        'Add Gemini API key first',
                                      ),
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
