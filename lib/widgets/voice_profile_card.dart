import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:velora/theme/app_colors.dart';
import 'package:velora/models/voice_profile.dart';

class VoiceProfileCard extends StatelessWidget {
  final VoiceProfile profile;
  final bool isSelected;
  final VoidCallback onTap;

  const VoiceProfileCard({
    super.key,
    required this.profile,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(16.0),
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkCard : const Color(0xFFF0F0F5),
          borderRadius: BorderRadius.circular(16.0),
          border: Border.all(
            color: isSelected
                ? AppColors.primary
                : (isDark
                    ? AppColors.darkCardBorder
                    : AppColors.lightCardBorder),
            width: isSelected ? 2.0 : 1.0,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.2),
                    blurRadius: 8.0,
                    spreadRadius: 1.0,
                  )
                ]
              : [],
        ),
        transform: Matrix4.diagonal3Values(
          isSelected ? 1.02 : 1.0,
          isSelected ? 1.02 : 1.0,
          1.0,
        ),
        transformAlignment: Alignment.center,
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [
                    profile.avatarGradientStart,
                    profile.avatarGradientEnd,
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: Center(
                child: Text(
                  profile.initials,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 18.0,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16.0),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    profile.name,
                    style: TextStyle(
                      fontSize: 16.0,
                      fontWeight: FontWeight.w600,
                      color:
                          isDark ? AppColors.darkTextPrimary : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 4.0),
                  Text(
                    profile.personality,
                    style: TextStyle(
                      fontSize: 13.0,
                      color: isDark
                          ? AppColors.darkTextSecondary
                          : Colors.grey.shade600,
                    ),
                  ),
                  const SizedBox(height: 6.0),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Gemini voice: ${profile.geminiVoiceName}',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12.0),
            Icon(
              isSelected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked,
              color: isSelected
                  ? AppColors.primary
                  : (isDark
                      ? AppColors.darkTextSecondary
                      : Colors.grey.shade500),
            ),
          ],
        ),
      ),
    );
  }
}
