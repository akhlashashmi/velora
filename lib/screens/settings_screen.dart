import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../models/voice_profile.dart';
import '../providers/session_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/voice_provider.dart';
import '../services/assistant_service.dart';
import '../services/gemini_api_checker.dart';
import '../theme/app_colors.dart';
import '../widgets/settings_tile.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final apiKey = ref.watch(apiKeyProvider);
    final themeMode = ref.watch(themeModeProvider);
    final voice = ref.watch(selectedVoiceProvider);
    final persona = ref.watch(selectedPersonaProvider);
    final language = ref.watch(languageProvider);
    final session = ref.watch(sessionProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor:
          isDark ? AppColors.darkBackground : AppColors.lightBackground,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Text(
          'Settings',
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.w600,
            fontSize: 22,
            color:
                isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
        children: [
          SettingsTile(
            icon: Icons.key,
            title: 'Gemini API Key',
            subtitle: (apiKey?.isEmpty ?? true)
                ? 'Not configured'
                : apiKey!.length > 12
                    ? '••••••••${apiKey.substring(apiKey.length - 4)}'
                    : 'Saved',
            onTap: () => context.push('/settings/api-key'),
          ),
          const SizedBox(height: 10),
          const _ConnectionTestTile(),

          const SizedBox(height: 24),
          _sectionHeader(
            context,
            isDark,
            'System Voice Assistant',
            'Make Velo AI your phone\'s default assistant app',
          ),
          const SizedBox(height: 8),
          SettingsTile(
            icon: Icons.assistant_rounded,
            title: 'Digital Assistant',
            subtitle: 'Android Settings',
            onTap: () => AssistantService.openAssistantSettings(),
          ),
          const SizedBox(height: 10),
          SettingsTile(
            icon: Icons.record_voice_over_rounded,
            title: 'Voice Interruption',
            subtitle: session.allowInterrupt ? 'Barge-in on' : 'Half-duplex',
            trailing: Switch.adaptive(
              value: session.allowInterrupt,
              activeTrackColor: AppColors.primary,
              onChanged: (val) {
                ref.read(sessionProvider.notifier).setAllowInterrupt(val);
              },
            ),
            onTap: () {
              ref
                  .read(sessionProvider.notifier)
                  .setAllowInterrupt(!session.allowInterrupt);
            },
          ),
          
          const SizedBox(height: 24),
          _sectionHeader(
            context,
            isDark,
            'Role & Language',
            'How your AI assistant behaves',
          ),
          const SizedBox(height: 8),
          SettingsTile(
            icon: persona.iconData,
            title: 'Persona',
            subtitle: persona.name,
            onTap: () => context.push('/settings/personas'),
          ),
          const SizedBox(height: 10),
          SettingsTile(
            icon: Icons.language_rounded,
            title: 'Language',
            subtitle: language,
            onTap: () => context.push('/settings/language'),
          ),

          const SizedBox(height: 24),
          _sectionHeader(
            context,
            isDark,
            'Assistant Voice',
            'Voice and gender of the AI',
          ),
          const SizedBox(height: 8),
          _GenderCard(
            context,
            title: 'Male Assistant',
            subtitle: 'Puck, Charon, Fenrir...',
            isSelected: voice.gender == VoiceGender.male,
            isDark: isDark,
            icon: Icons.man_rounded,
            onTap: () {
              if (voice.gender != VoiceGender.male) {
                ref
                    .read(settingsProvider.notifier)
                    .updateVoiceId(VoiceProfile.maleVoices.first.id);
              }
              context.push('/settings/voice');
            },
          ),
          const SizedBox(height: 10),
          _GenderCard(
            context,
            title: 'Female Assistant',
            subtitle: 'Kore, Aoede, Leda...',
            isSelected: voice.gender == VoiceGender.female,
            isDark: isDark,
            icon: Icons.woman_rounded,
            onTap: () {
              if (voice.gender != VoiceGender.female) {
                ref
                    .read(settingsProvider.notifier)
                    .updateVoiceId(VoiceProfile.femaleVoices.first.id);
              }
              context.push('/settings/voice');
            },
          ),
          const SizedBox(height: 10),
          SettingsTile(
            icon: Icons.graphic_eq_rounded,
            title: 'Current Voice',
            subtitle: '${voice.name} (${voice.descriptor})',
            onTap: () => context.push('/settings/voice'),
          ),
          
          const SizedBox(height: 24),
          _sectionHeader(
            context,
            isDark,
            'Appearance',
            'Professional dark and light themes',
          ),
          const SizedBox(height: 8),
          SettingsTile(
            icon: Icons.palette_outlined,
            title: 'Theme',
            subtitle: switch (themeMode) {
              ThemeMode.light => 'Light',
              ThemeMode.dark => 'Dark',
              ThemeMode.system => 'System',
            },
            onTap: () => context.push('/settings/theme'),
          ),
          const SizedBox(height: 24),
          _sectionHeader(
            context,
            isDark,
            'Diagnostics & Logs',
            'Live traffic, connection events, and system logs',
          ),
          const SizedBox(height: 8),
          SettingsTile(
            icon: Icons.terminal_rounded,
            title: 'Diagnostic Logs',
            subtitle: 'Live events',
            onTap: () => context.push('/settings/logs'),
          ),
          const SizedBox(height: 32),
          Center(
            child: Column(
              children: [
                Text(
                  'Powered by gemini-3.8-live',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: isDark
                        ? AppColors.darkTextTertiary
                        : AppColors.lightTextTertiary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Realtime bidirectional audio · 24 kHz output',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: isDark
                        ? AppColors.darkTextTertiary
                        : AppColors.lightTextTertiary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ].animate(interval: 30.ms).fadeIn(duration: 180.ms).slideY(begin: 0.06, duration: 200.ms, curve: Curves.easeOut),
      ),
    );
  }

  Widget _sectionHeader(
    BuildContext context,
    bool isDark,
    String title,
    String subtitle,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.poppins(
              fontSize: 15.5,
              fontWeight: FontWeight.w600,
              color:
                  isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            subtitle,
            style: GoogleFonts.inter(
              fontSize: 12,
              color:
                  isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Runs a REAL network request against the Gemini API to validate the key.
class _ConnectionTestTile extends ConsumerStatefulWidget {
  const _ConnectionTestTile();

  @override
  ConsumerState<_ConnectionTestTile> createState() =>
      _ConnectionTestTileState();
}

class _ConnectionTestTileState extends ConsumerState<_ConnectionTestTile> {
  bool _testing = false;
  ConnectionTestResult? _result;

  Future<void> _runTest() async {
    final apiKey = ref.read(apiKeyProvider) ?? '';
    if (apiKey.trim().isEmpty) {
      setState(() {
        _result = const ConnectionTestResult(
          false,
          'No API key saved.',
        );
      });
      return;
    }

    setState(() {
      _testing = true;
      _result = null;
    });

    final result = await GeminiApiChecker.testApiKey(apiKey);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _result = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;

    String? subtitle;
    Color? statusColor;
    if (_testing) {
      subtitle = 'Checking Google…';
    } else if (result != null) {
      subtitle = result.ok ? 'Google OK' : 'Failed';
      statusColor = result.ok ? AppColors.success : AppColors.error;
    }

    return SettingsTile(
      icon: Icons.wifi_tethering_rounded,
      title: 'Test Connection',
      subtitle: subtitle ?? 'Verify key',
      trailing: _testing
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : result == null
              ? null
              : Icon(
                  result.ok
                      ? Icons.check_circle_rounded
                      : Icons.cancel_rounded,
                  color: statusColor,
                  size: 20,
                ),
      onTap: _testing ? null : _runTest,
    );
  }
}

class _GenderCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool isSelected;
  final bool isDark;
  final IconData icon;
  final VoidCallback onTap;

  const _GenderCard(
    BuildContext context, {
    required this.title,
    required this.subtitle,
    required this.isSelected,
    required this.isDark,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkCard : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected
                  ? AppColors.primary
                  : (isDark
                      ? AppColors.darkCardBorder
                      : const Color(0xFFE2E8F0)),
              width: isSelected ? 1.8 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: AppColors.primaryGradient,
                ),
                child: Icon(icon, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: isDark
                            ? AppColors.darkTextPrimary
                            : AppColors.lightTextPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        subtitle,
                        textAlign: TextAlign.end,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: isDark
                              ? AppColors.darkTextSecondary
                              : AppColors.lightTextSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                isSelected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: isSelected
                    ? AppColors.primary
                    : (isDark
                        ? AppColors.darkTextSecondary
                        : AppColors.lightTextSecondary),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
