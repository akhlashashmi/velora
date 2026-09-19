import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:velora/theme/app_colors.dart';
import 'package:velora/widgets/glowing_orb.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) context.go('/home');
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black, // Pure black background
      body: Stack(
        children: [
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const GlowingOrb(
                  size: 180,
                  isAnimating: true,
                  amplitude: 0.5,
                ).animate().fade(duration: 800.ms).scale(begin: const Offset(0.8, 0.8)),
                const SizedBox(height: 32),
                Text(
                  'Velo',
                  style: GoogleFonts.poppins(
                    fontSize: 48,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ).animate().fade(delay: 400.ms, duration: 600.ms).slideY(begin: 0.2),
                const SizedBox(height: 8),
                Text(
                  'Your AI Voice Companion',
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    color: AppColors.darkTextSecondary,
                  ),
                ).animate().fade(delay: 800.ms, duration: 600.ms),
              ],
            ),
          ),
          Positioned(
            bottom: 80,
            left: 0,
            right: 0,
            child: Column(
              children: [
                const Icon(
                  Icons.auto_awesome,
                  size: 20,
                  color: AppColors.primary,
                ).animate(onPlay: (controller) => controller.repeat(reverse: true))
                 .scale(begin: const Offset(0.8, 0.8), end: const Offset(1.2, 1.2), duration: 1000.ms),
                const SizedBox(height: 8),
                Text(
                  'Powered by Gemini 3.8 Live',
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    color: AppColors.darkTextTertiary,
                  ),
                ).animate().fade(delay: 1200.ms, duration: 600.ms),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
