import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:velora/theme/app_colors.dart';
import 'package:velora/providers/settings_provider.dart';

class ThemeScreen extends ConsumerWidget {
  const ThemeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final themeMode = ref.watch(themeModeProvider);

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBackground : AppColors.lightBackground,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary),
          onPressed: () => context.pop(),
        ),
        title: Text(
          'Theme',
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.w600,
            color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          _buildThemeCard(
            context,
            ref,
            title: 'Dark',
            description: 'A sleek and modern look for low light.',
            mode: ThemeMode.dark,
            currentMode: themeMode,
            isDarkBg: true,
            isCurrentlyDark: isDark,
          ),
          const SizedBox(height: 16),
          _buildThemeCard(
            context,
            ref,
            title: 'Light',
            description: 'Clean and fresh experience for daytime.',
            mode: ThemeMode.light,
            currentMode: themeMode,
            isDarkBg: false,
            isCurrentlyDark: isDark,
          ),
        ],
      ),
    );
  }

  Widget _buildThemeCard(
    BuildContext context,
    WidgetRef ref, {
    required String title,
    required String description,
    required ThemeMode mode,
    required ThemeMode currentMode,
    required bool isDarkBg,
    required bool isCurrentlyDark,
  }) {
    final isSelected = mode == currentMode;
    final cardColor = isDarkBg ? AppColors.darkSurface : AppColors.lightSurface;
    final textColor = isDarkBg ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final subtitleColor = isDarkBg ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final previewBg = isDarkBg ? AppColors.darkBackground : AppColors.lightBackground;

    return GestureDetector(
      onTap: () {
        ref.read(settingsProvider.notifier).updateThemeMode(mode);
      },
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? AppColors.primary : Colors.transparent,
            width: 2,
          ),
          boxShadow: [
            if (!isCurrentlyDark)
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: previewBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.withValues(alpha: 0.2)),
              ),
              child: Center(
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: isDarkBg ? AppColors.darkCard : AppColors.lightCard,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.poppins(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      color: subtitleColor,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Icon(
              isSelected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
              color: isSelected ? AppColors.primary : (isDarkBg ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
