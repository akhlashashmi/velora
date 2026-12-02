import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/session_provider.dart';
import '../providers/settings_provider.dart';
import '../widgets/app_page.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with TickerProviderStateMixin {
  Timer? _timer;
  late final AnimationController _breathing;
  late final AnimationController _entrance;
  late final Animation<double> _markFade;
  late final Animation<double> _markScale;
  late final Animation<double> _titleFade;
  late final Animation<Offset> _titleSlide;
  bool? _reduceMotion;

  @override
  void initState() {
    super.initState();
    _breathing = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    _entrance = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _markFade = _entrance.drive(
      CurveTween(curve: const Interval(0, 0.65, curve: Curves.easeOut)),
    );
    _markScale = Tween(begin: 0.9, end: 1.0).animate(
      CurvedAnimation(
        parent: _entrance,
        curve: const Interval(0, 0.8, curve: Curves.easeOutCubic),
      ),
    );
    _titleFade = _entrance.drive(
      CurveTween(curve: const Interval(0.25, 1, curve: Curves.easeOut)),
    );
    _titleSlide = Tween(begin: const Offset(0, 0.16), end: Offset.zero).animate(
      CurvedAnimation(
        parent: _entrance,
        curve: const Interval(0.25, 1, curve: Curves.easeOutCubic),
      ),
    );
    if (ref.read(sessionProvider).isSessionActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go('/home');
      });
    } else {
      _timer = Timer(const Duration(milliseconds: 1200), _openStartPage);
    }
  }

  Future<void> _openStartPage() async {
    await ref.read(settingsProvider.notifier).ready;
    if (!mounted) return;
    final seen = ref.read(hasSeenOnboardingProvider);
    context.go(seen ? '/home' : '/onboarding');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion == reduceMotion) return;
    _reduceMotion = reduceMotion;
    if (reduceMotion) {
      _entrance.value = 1;
      _breathing.stop();
    } else {
      _entrance.forward();
      _breathing.repeat();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _entrance.dispose();
    _breathing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: Stack(
        children: [
          const PageGlow(),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = (constraints.maxWidth * 0.48)
                    .clamp(128.0, 184.0)
                    .clamp(0.0, constraints.maxHeight * 0.45);

                return Align(
                  alignment: const Alignment(0, -0.08),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ExcludeSemantics(
                          child: FadeTransition(
                            opacity: _markFade,
                            child: ScaleTransition(
                              scale: _markScale,
                              child: AnimatedBuilder(
                                animation: _breathing,
                                builder: (context, _) {
                                  final progress = _breathing.value;
                                  final breath = reduceMotion
                                      ? 0.5
                                      : Curves.easeInOut.transform(
                                          progress < 0.5
                                              ? progress * 2
                                              : (1 - progress) * 2,
                                        );
                                  return Transform.scale(
                                    scale: 0.98 + breath * 0.03,
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        if (!reduceMotion)
                                          Positioned.fill(
                                            child: Transform.scale(
                                              scale: 1 + progress * 0.24,
                                              child: DecoratedBox(
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: colors.accent
                                                        .withValues(
                                                          alpha:
                                                              0.2 *
                                                              (1 - progress),
                                                        ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        Container(
                                          width: size,
                                          height: size,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: colors.surface,
                                            border: Border.all(
                                              color: colors.accent.withValues(
                                                alpha: 0.3 + breath * 0.15,
                                              ),
                                            ),
                                            gradient: RadialGradient(
                                              center: const Alignment(
                                                -0.3,
                                                -0.4,
                                              ),
                                              colors: colors.dark
                                                  ? const [
                                                      Color(0xFF23274A),
                                                      Color(0xFF101321),
                                                      Color(0xFF080A12),
                                                    ]
                                                  : const [
                                                      Color(0xFFFFFFFF),
                                                      Color(0xFFEEF0FF),
                                                      Color(0xFFE2E7FA),
                                                    ],
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: const Color(0xFF6366F1)
                                                    .withValues(
                                                      alpha:
                                                          (colors.dark
                                                              ? 0.10
                                                              : 0.06) +
                                                          breath * 0.04,
                                                    ),
                                                blurRadius: 48,
                                                spreadRadius: 8,
                                              ),
                                            ],
                                          ),
                                          child: Icon(
                                            Icons.mic_none_rounded,
                                            size: size * 0.34,
                                            color: colors.dark
                                                ? const Color(0xFFE0E7FF)
                                                : colors.accent,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 32),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: FadeTransition(
                            opacity: _titleFade,
                            child: SlideTransition(
                              position: _titleSlide,
                              child: Text(
                                'Velora',
                                style: colors.heading.copyWith(
                                  fontSize: 48,
                                  letterSpacing: -1.3,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
