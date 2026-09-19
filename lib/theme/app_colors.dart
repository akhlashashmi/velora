import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  // Primary Accent
  static const Color primary = Color(0xFF6C63FF);
  static const Color primaryLight = Color(0xFF7B68EE);
  static const Color primaryDark = Color(0xFF5A52D5);
  static const Color secondary = Color(0xFF9D4EDD);
  static const Color accent = Color(0xFFE040FB);

  // Dark Theme
  static const Color darkBackground = Color(0xFF000000);
  static const Color darkSurface = Color(0xFF0D0D14);
  static const Color darkCard = Color(0xFF1A1A2E);
  static const Color darkCardBorder = Color(0xFF2A2A3E);
  static const Color darkTextPrimary = Color(0xFFFFFFFF);
  static const Color darkTextSecondary = Color(0xFF9E9EB8);
  static const Color darkTextTertiary = Color(0xFF6B6B80);

  // Light Theme
  static const Color lightBackground = Color(0xFFF8F9FA);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightCard = Color(0xFFF0F0F5);
  static const Color lightCardBorder = Color(0xFFE0E0E8);
  static const Color lightTextPrimary = Color(0xFF1A1A2E);
  static const Color lightTextSecondary = Color(0xFF6B6B80);
  static const Color lightTextTertiary = Color(0xFF9E9EB8);

  // Orb Gradient
  static const List<Color> orbGradient = [
    Color(0xFF6C63FF),
    Color(0xFF9D4EDD),
    Color(0xFFE040FB),
  ];

  static const List<Color> orbGlowDark = [
    Color(0x406C63FF),
    Color(0x209D4EDD),
    Color(0x00000000),
  ];

  static const List<Color> orbGlowLight = [
    Color(0x606C63FF),
    Color(0x309D4EDD),
    Color(0x00FFFFFF),
  ];

  // Status
  static const Color success = Color(0xFF4CAF50);
  static const Color error = Color(0xFFFF5252);
  static const Color warning = Color(0xFFFFB74D);

  // Gradient for buttons
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [primary, secondary],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient buttonGradient = LinearGradient(
    colors: [Color(0xFF6C63FF), Color(0xFF7B68EE)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}
