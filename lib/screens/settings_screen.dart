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
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back,
            color:
                isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
          ),
          onPressed: () => context.pop(),
        ),
        title: Text(
          'Settings',
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.w600,
            color:
                isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          SettingsTile(
            icon: Icons.key,
            title: 'Gemini API Key',
            subtitle: (apiKey?.isEmpty ?? true)
                ? 'Not configured — required for calls'
                : apiKey!.length > 12
                    ? '••••••••••${apiKey.substring(apiKey.length - 6)}'
                    : 'Saved',
            trailing: const Icon(Icons.chevron_right, color: Colors.grey),
            onTap: () => context.push('/settings/api-key'),
          ),
          const SizedBox(height: 12),
          const _ConnectionTestTile(),

          const SizedBox(height: 28),
          _sectionHeader(
            context,
            isDark,
            'System Voice Assistant',
            'Make Velo AI your phone\'s default assistant app',
          ),
          const SizedBox(height: 8),
          SettingsTile(
            icon: Icons.assistant_rounded,
            title: 'Default Digital Assistant App',
            subtitle:
                'Tap to open Android Settings and select Velo AI instead of Gemini',
            trailing: const Icon(Icons.chevron_right, color: Colors.grey),
            onTap: () => AssistantService.openAssistantSettings(),
          ),
          const SizedBox(height: 12),
          SettingsTile(
            icon: Icons.record_voice_over_rounded,
            title: 'Voice Interruption (Barge-in)',
            subtitle: session.allowInterrupt
                ? 'Active — speak or tap to interrupt assistant anytime'
                : 'Disabled — half-duplex echo protection active',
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
          
          const SizedBox(height: 28),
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
            trailing: const Icon(Icons.chevron_right, color: Colors.grey),
            onTap: () => context.push('/settings/personas'),
          ),
          const SizedBox(height: 12),
          SettingsTile(
            icon: Icons.language_rounded,
            title: 'Language',
            subtitle: language,
            trailing: const Icon(Icons.chevron_right, color: Colors.grey),
            onTap: () => context.push('/settings/language'),
          ),

          const SizedBox(height: 28),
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
            subtitle: 'Puck, Charon, Fenrir, Orus, Iapetus',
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
          const SizedBox(height: 12),
          _GenderCard(
            context,
            title: 'Female Assistant',
            subtitle: 'Kore, Aoede, Leda, Zephyr, Achernar',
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
          const SizedBox(height: 12),
          SettingsTile(
            icon: Icons.graphic_eq_rounded,
            title: 'Current Voice',
            subtitle:
                '${voice.name} · ${voice.personality} · ${voice.gender == VoiceGender.female ? "Female" : "Male"}',
            trailing: const Icon(Icons.chevron_right, color: Colors.grey),
            onTap: () => context.push('/settings/voice'),
          ),
          
          const SizedBox(height: 28),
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
            trailing: const Icon(Icons.chevron_right, color: Colors.grey),
            onTap: () => context.push('/settings/theme'),
          ),
          const SizedBox(height: 28),
          _sectionHeader(
            context,
            isDark,
            'Diagnostics & Logs',
            'Live traffic, connection events, and system logs',
          ),
          const SizedBox(height: 8),
          SettingsTile(
            icon: Icons.terminal_rounded,
            title: 'Diagnostic Console & Logs',
            subtitle: 'Real-time WebSocket events, audio stream & errors',
            trailing: const Icon(Icons.chevron_right, color: Colors.grey),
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
        ].animate(interval: 40.ms).fadeIn(duration: 200.ms).slideY(begin: 0.1, duration: 250.ms, curve: Curves.easeOut),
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
      padding: const EdgeInsets.symmetric(horizontal: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.poppins(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color:
                  isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: GoogleFonts.inter(
              fontSize: 13,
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
          'No API key saved. Add one first.',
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
      subtitle = 'Contacting Google…';
    } else if (result != null) {
      subtitle = result.message;
      statusColor = result.ok ? AppColors.success : AppColors.error;
    }

    return SettingsTile(
      icon: Icons.wifi_tethering_rounded,
      title: 'Test Connection',
      subtitle: subtitle ?? 'Verify your API key with a real request',
      trailing: _testing
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : result == null
              ? const Icon(Icons.chevron_right, color: Colors.grey)
              : Icon(
                  result.ok
                      ? Icons.check_circle_rounded
                      : Icons.cancel_rounded,
                  color: statusColor,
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
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkCard : AppColors.lightCard,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected
                  ? AppColors.primary
                  : (isDark
                      ? AppColors.darkCardBorder
                      : AppColors.lightCardBorder),
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: AppColors.primaryGradient,
                ),
                child: Icon(icon, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? AppColors.darkTextPrimary
                            : AppColors.lightTextPrimary,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: isDark
                            ? AppColors.darkTextSecondary
                            : AppColors.lightTextSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                isSelected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: isSelected
                    ? AppColors.primary
                    : (isDark
                        ? AppColors.darkTextSecondary
                        : AppColors.lightTextSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
