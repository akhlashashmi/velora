import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// A dynamic, high-framerate crystal orb with fluid plasma wave harmonics,
/// floating energy motes, real-time voice amplitude reactivity, and acoustic ripples.
class GlowingOrb extends StatefulWidget {
  final double size;
  final bool isSpeaking;
  final bool isListening;
  final bool isAnimating;
  final double amplitude;
  final ValueListenable<double>? audioLevelNotifier;
  final VoidCallback? onTap;

  const GlowingOrb({
    super.key,
    this.size = 250.0,
    this.isSpeaking = false,
    this.isListening = false,
    this.isAnimating = false,
    this.amplitude = 0.5,
    this.audioLevelNotifier,
    this.onTap,
  });

  @override
  State<GlowingOrb> createState() => _GlowingOrbState();
}

class _GlowingOrbState extends State<GlowingOrb>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    // Fast 1300ms cycle for silky-smooth, fluid, hypnotic flow
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1300),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Determine target amplitude multiplier based on state
    final double targetAmp = widget.isSpeaking
        ? 1.55
        : (widget.isListening
            ? 1.10
            : (widget.isAnimating ? 0.90 : 0.55));

    final listenables = <Listenable>[_controller];
    if (widget.audioLevelNotifier != null) {
      listenables.add(widget.audioLevelNotifier!);
    }

    return GestureDetector(
      onTap: widget.onTap,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: targetAmp),
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        builder: (context, smoothAmp, _) {
          return AnimatedBuilder(
            animation: Listenable.merge(listenables),
            builder: (context, child) {
              final animVal = _controller.value;
              final audioVal = widget.audioLevelNotifier?.value ?? 0.0;

              // Organic breathing scale + audio energy pulse
              final breath = math.sin(animVal * 2 * math.pi) * 0.025 * smoothAmp;
              final audioPulse = (audioVal * 0.07).clamp(0.0, 0.12);
              final totalScale = 1.0 + breath + audioPulse;

              return Transform.scale(
                scale: totalScale,
                child: SizedBox(
                  width: widget.size,
                  height: widget.size,
                  child: CustomPaint(
                    size: Size(widget.size, widget.size),
                    painter: _PlasmaOrbPainter(
                      animValue: animVal,
                      ampMultiplier: smoothAmp,
                      audioLevel: audioVal,
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _PlasmaOrbPainter extends CustomPainter {
  final double animValue;
  final double ampMultiplier;
  final double audioLevel;

  _PlasmaOrbPainter({
    required this.animValue,
    required this.ampMultiplier,
    required this.audioLevel,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width * 0.43;
    final effectiveAudio = audioLevel.clamp(0.0, 1.0);

    // -------------------------------------------------------------------------
    // 1. Acoustic Expanding Sonar Ripple Rings (Aura pulses on speech)
    // -------------------------------------------------------------------------
    for (int i = 0; i < 2; i++) {
      final ringProgress = (animValue + (i * 0.5)) % 1.0;
      final ringRadius = radius + (ringProgress * radius * 0.40);
      final ringAlpha = ((1.0 - ringProgress) * (0.12 * ampMultiplier + effectiveAudio * 0.40))
          .clamp(0.0, 0.85);

      if (ringAlpha > 0.01) {
        final ringPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.0, 2.2 - (ringProgress * 1.2))
          ..color = const Color(0xFF818CF8).withValues(alpha: ringAlpha)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
        canvas.drawCircle(center, ringRadius, ringPaint);
      }
    }

    // -------------------------------------------------------------------------
    // 2. Multi-layered Ambient Glow Bloom (Expands with voice amplitude)
    // -------------------------------------------------------------------------
    final outerGlowRadius = radius * (1.52 + (effectiveAudio * 0.35));
    final ambientGlow = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFF4338CA).withValues(
            alpha: (0.32 * ampMultiplier + effectiveAudio * 0.40 + 0.08).clamp(0.0, 0.85),
          ),
          const Color(0xFF7C3AED).withValues(
            alpha: (0.22 * ampMultiplier + effectiveAudio * 0.25 + 0.04).clamp(0.0, 0.65),
          ),
          const Color(0xFF06B6D4).withValues(
            alpha: (0.09 * ampMultiplier + effectiveAudio * 0.20).clamp(0.0, 0.45),
          ),
          Colors.transparent,
        ],
        stops: const [0.30, 0.62, 0.84, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: outerGlowRadius))
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 32 + effectiveAudio * 16);
    canvas.drawCircle(center, outerGlowRadius, ambientGlow);

    // -------------------------------------------------------------------------
    // 3. Focused Vibrant Halo Ring (Pulsates in sync with waves)
    // -------------------------------------------------------------------------
    final haloPulse = math.sin(animValue * 2 * math.pi);
    final auraRing = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2 + (effectiveAudio * 1.5)
      ..color = const Color(0xFF818CF8).withValues(
        alpha: (0.24 + 0.12 * haloPulse + effectiveAudio * 0.35).clamp(0.0, 0.85),
      )
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
    canvas.drawCircle(center, radius * 1.05, auraRing);

    // -------------------------------------------------------------------------
    // 4. Deep Obsidian Crystal Sphere Core
    // -------------------------------------------------------------------------
    final sphereBg = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.0, -0.22),
        colors: const [
          Color(0xFF0F1528),
          Color(0xFF060914),
          Color(0xFF010206),
        ],
        stops: const [0.25, 0.70, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, sphereBg);

    // -------------------------------------------------------------------------
    // 5. Sphere Interior (Clipped to crystal glass bounds)
    // -------------------------------------------------------------------------
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: center, radius: radius - 1.5)),
    );

    // Atmospheric Nebula Core Glow
    final innerCoreGlow = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFF8B5CF6).withValues(
            alpha: (0.42 * ampMultiplier + effectiveAudio * 0.30 + 0.10).clamp(0.0, 0.90),
          ),
          const Color(0xFF3B82F6).withValues(
            alpha: (0.24 * ampMultiplier + effectiveAudio * 0.20 + 0.05).clamp(0.0, 0.70),
          ),
          Colors.transparent,
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius * 0.85))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 20);
    canvas.drawCircle(center, radius * 0.85, innerCoreGlow);

    // Floating Energy Embers / Plasma Sparks inside crystal sphere
    final emberPaint = Paint()..style = PaintingStyle.fill;
    for (int i = 0; i < 7; i++) {
      final speedFactor = 0.75 + (i * 0.18);
      final emberProgress = (animValue * speedFactor + (i * 0.785)) % 1.0;
      final angle = emberProgress * 2 * math.pi;
      final orbitR = radius * (0.25 + (i % 4) * 0.16) + math.sin(animValue * 3 * math.pi + i) * 5;
      final px = center.dx + math.cos(angle) * orbitR;
      final py = center.dy + math.sin(angle) * (orbitR * 0.58) + math.sin(animValue * 4 * math.pi + i) * 3;
      final emberAlpha = (0.25 + 0.65 * math.sin(emberProgress * math.pi)) * ampMultiplier;

      emberPaint.color = (i % 2 == 0 ? const Color(0xFF67E8F9) : const Color(0xFFF472B6))
          .withValues(alpha: emberAlpha.clamp(0.0, 0.90));
      emberPaint.maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5);
      canvas.drawCircle(Offset(px, py), 2.2 + (effectiveAudio * 1.6), emberPaint);
    }

    // -------------------------------------------------------------------------
    // 6. Multi-Harmonic Fluid Undulating Ribbons
    // -------------------------------------------------------------------------
    final audioBoost = effectiveAudio * 22.0;

    // Ribbon 1: Deep Indigo/Midnight Plasma Base Wave
    _drawFluidWave(
      canvas: canvas,
      size: size,
      center: center,
      phase: animValue * 2 * math.pi,
      amplitude: 22 * ampMultiplier + audioBoost * 0.8,
      strokeWidth: 38 * ampMultiplier + audioBoost * 0.4,
      gradient: const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Color(0xFF1E1B4B),
          Color(0xFF6D28D9),
          Color(0xFF2563EB),
          Color(0xFF4338CA),
        ],
      ),
      blur: 7.0,
    );

    // Ribbon 2: Mid Radiant Fuchsia-Purple Energy Wave
    _drawFluidWave(
      canvas: canvas,
      size: size,
      center: center,
      phase: (animValue * 2 * math.pi) + 2.15,
      amplitude: 28 * ampMultiplier + audioBoost * 1.1,
      strokeWidth: 26 * ampMultiplier + audioBoost * 0.5,
      gradient: const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Color(0xFF4F46E5),
          Color(0xFFC026D3),
          Color(0xFFEC4899),
          Color(0xFF6366F1),
        ],
      ),
      blur: 3.2,
    );

    // Ribbon 3: Vibrant Electric Cyan-Violet Crest
    _drawFluidWave(
      canvas: canvas,
      size: size,
      center: center,
      phase: (animValue * 2 * math.pi) + 4.25,
      amplitude: 18 * ampMultiplier + audioBoost * 0.9,
      strokeWidth: 14 * ampMultiplier + audioBoost * 0.3,
      gradient: const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Color(0xFF38BDF8),
          Color(0xFFE879F9),
          Color(0xFF22D3EE),
        ],
      ),
      blur: 1.4,
    );

    // Ribbon 4: Central Brilliant White-Cyan Plasma Filament
    _drawFluidWave(
      canvas: canvas,
      size: size,
      center: center,
      phase: (animValue * 2 * math.pi) + 5.60,
      amplitude: 10 * ampMultiplier + audioBoost * 0.6,
      strokeWidth: 4.5 * ampMultiplier + (effectiveAudio * 3.0),
      gradient: const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Color(0xFFBAE6FD),
          Color(0xFFFFFFFF),
          Color(0xFFE0E7FF),
        ],
      ),
      blur: 0.6,
    );

    canvas.restore();

    // -------------------------------------------------------------------------
    // 7. Luminous Glass Specular Rim Border
    // -------------------------------------------------------------------------
    final rimGradient = SweepGradient(
      colors: [
        const Color(0xFF60A5FA).withValues(alpha: 0.90),
        const Color(0xFFC084FC).withValues(alpha: 0.50),
        const Color(0xFF2563EB).withValues(alpha: 0.85),
        const Color(0xFF818CF8).withValues(alpha: 0.55),
        const Color(0xFF60A5FA).withValues(alpha: 0.90),
      ],
      transform: GradientRotation(animValue * 2 * math.pi * 0.5),
    );

    final rimPaint = Paint()
      ..shader = rimGradient.createShader(Rect.fromCircle(center: center, radius: radius))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    canvas.drawCircle(center, radius - 1, rimPaint);

    // -------------------------------------------------------------------------
    // 8. Top Specular Glass Glare Refraction
    // -------------------------------------------------------------------------
    final shinePath = Path();
    shinePath.addArc(
      Rect.fromCircle(center: Offset(center.dx, center.dy + 2.5), radius: radius - 2.5),
      -math.pi * 0.78,
      math.pi * 0.56,
    );
    final shinePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..shader = LinearGradient(
        colors: [
          Colors.white.withValues(alpha: 0.0),
          Colors.white.withValues(alpha: 0.48),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawPath(shinePath, shinePaint);
  }

  void _drawFluidWave({
    required Canvas canvas,
    required Size size,
    required Offset center,
    required double phase,
    required double amplitude,
    required double strokeWidth,
    required Gradient gradient,
    required double blur,
  }) {
    final verticalOffset = center.dy;
    final path = Path();

    bool first = true;
    for (double x = 0; x <= size.width; x += 2.0) {
      final progress = x / size.width;
      // Multi-harmonic equation for fluid liquid motion
      final y = verticalOffset +
          math.sin((progress * 2 * math.pi) + phase) * amplitude +
          math.cos((progress * 4.2 * math.pi) - phase * 0.9) * (amplitude * 0.36) +
          math.sin((progress * 6.5 * math.pi) + phase * 1.3) * (amplitude * 0.16);

      if (first) {
        path.moveTo(x, y);
        first = false;
      } else {
        path.lineTo(x, y);
      }
    }

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(strokeWidth, 1.0)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = gradient.createShader(
        Rect.fromLTWH(0, verticalOffset - amplitude * 1.5, size.width, amplitude * 3),
      );

    if (blur > 0) {
      paint.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
    }

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _PlasmaOrbPainter oldDelegate) {
    return oldDelegate.animValue != animValue ||
        oldDelegate.ampMultiplier != ampMultiplier ||
        oldDelegate.audioLevel != audioLevel;
  }
}
