import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../agent/agent_providers.dart';
import '../providers/session_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/voice_provider.dart';
import '../services/gemini_api_checker.dart';
import '../theme/app_colors.dart';
import '../widgets/app_page.dart';
import '../widgets/settings_tile.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final apiKey = ref.watch(apiKeyProvider);
    final themeMode = ref.watch(themeModeProvider);
    final voice = ref.watch(selectedVoiceProvider);
    final model = ref.watch(selectedModelProvider);
    final persona = ref.watch(selectedPersonaProvider);
    final language = ref.watch(languageProvider);
    final agentEnabled = ref.watch(agentToolsEnabledProvider);
    final reminderCount =
        ref.watch(remindersStreamProvider).value?.length ?? 0;
    final allowInterrupt = ref.watch(
      sessionProvider.select((state) => state.allowInterrupt),
    );
    final hasApiKey = apiKey != null && apiKey.isNotEmpty;

    return AppPage(
      title: 'Settings',
      body: ListView(
        padding: AppPage.contentPadding,
        children: [
          _SettingsGroup(
            label: 'Connection',
            children: [
              SettingsTile(
                grouped: true,
                icon: Icons.key_rounded,
                iconSelected: hasApiKey,
                title: 'Gemini API key',
                subtitle: !hasApiKey
                    ? 'Not configured'
                    : apiKey.length > 12
                    ? 'Saved · ••••${apiKey.substring(apiKey.length - 4)}'
                    : 'Saved',
                subtitleMaxLines: 1,
                onTap: () => context.push('/settings/api-key'),
              ),
              const _ConnectionTestTile(),
            ],
          ),
          const SizedBox(height: 20),
          _SettingsGroup(
            label: 'Assistant',
            children: [
              SettingsTile(
                grouped: true,
                icon: persona.iconData,
                title: 'Persona',
                subtitle: persona.name,
                subtitleMaxLines: 1,
                onTap: () => context.push('/settings/personas'),
              ),
              SettingsTile(
                grouped: true,
                icon: Icons.auto_awesome_rounded,
                title: 'Live model',
                subtitle: model.name,
                subtitleMaxLines: 1,
                onTap: () => context.push('/settings/model'),
              ),
              SettingsTile(
                grouped: true,
                icon: Icons.graphic_eq_rounded,
                title: 'Voice',
                subtitle: '${voice.name} · ${voice.descriptor}',
                subtitleMaxLines: 1,
                onTap: () => context.push('/settings/voice'),
              ),
              SettingsTile(
                grouped: true,
                icon: Icons.language_rounded,
                title: 'Language',
                subtitle: language,
                subtitleMaxLines: 1,
                onTap: () => context.push('/settings/language'),
              ),
              SettingsTile(
                grouped: true,
                icon: Icons.record_voice_over_rounded,
                iconSelected: allowInterrupt,
                title: 'Voice interruption',
                subtitle: 'Speak while Velora is replying',
                subtitleMaxLines: 1,
                trailing: Switch.adaptive(
                  value: allowInterrupt,
                  activeTrackColor: AppColors.primary,
                  onChanged: ref
                      .read(sessionProvider.notifier)
                      .setAllowInterrupt,
                ),
                onTap: () => ref
                    .read(sessionProvider.notifier)
                    .setAllowInterrupt(!allowInterrupt),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _SettingsGroup(
            label: 'Preferences',
            children: [
              SettingsTile(
                grouped: true,
                icon: Icons.palette_outlined,
                title: 'Appearance',
                subtitle: switch (themeMode) {
                  ThemeMode.light => 'Light',
                  ThemeMode.dark => 'Dark',
                  ThemeMode.system => 'System',
                },
                subtitleMaxLines: 1,
                onTap: () => context.push('/settings/theme'),
              ),
              SettingsTile(
                grouped: true,
                icon: Icons.smart_toy_outlined,
                iconSelected: agentEnabled,
                title: 'Agent tools & permissions',
                subtitle: agentEnabled
                    ? 'Alarms & reminders active'
                    : 'Tools disabled',
                subtitleMaxLines: 1,
                onTap: () => context.push('/settings/tools'),
              ),
              SettingsTile(
                grouped: true,
                icon: Icons.notifications_active_outlined,
                title: 'Tasks & Reminders',
                subtitle: reminderCount == 1
                    ? '1 saved reminder'
                    : '$reminderCount saved reminders',
                subtitleMaxLines: 1,
                onTap: () => context.push('/reminders'),
              ),
              SettingsTile(
                grouped: true,
                icon: Icons.auto_awesome_outlined,
                title: 'App intro',
                subtitle: 'Replay welcome overview',
                subtitleMaxLines: 1,
                onTap: () {
                  ref.read(settingsProvider.notifier).resetOnboarding();
                  context.go('/onboarding');
                },
              ),
            ],
          ),
          const SizedBox(height: 20),
          _SettingsGroup(
            label: 'System',
            children: [
              SettingsTile(
                grouped: true,
                icon: Icons.assistant_outlined,
                title: 'Digital assistant',
                subtitle: 'System assistant setup',
                subtitleMaxLines: 1,
                onTap: () => context.push('/settings/assistant'),
              ),
              SettingsTile(
                grouped: true,
                icon: Icons.terminal_rounded,
                title: 'Diagnostic logs',
                subtitle: 'Live connection events',
                subtitleMaxLines: 1,
                onTap: () => context.push('/settings/logs'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _SettingsGroup(
            label: 'About',
            children: [
              SettingsTile(
                grouped: true,
                icon: Icons.privacy_tip_outlined,
                title: 'Privacy & data',
                subtitle: 'View privacy policy',
                subtitleMaxLines: 1,
                onTap: () => _openPrivacyPolicy(context),
              ),
              SettingsTile(
                grouped: true,
                icon: Icons.description_outlined,
                title: 'Open-source licenses',
                subtitle: 'Third-party package licenses',
                subtitleMaxLines: 1,
                onTap: () => context.push('/settings/licenses'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Center(
            child: Text(
              'Velora AI · v1.0.0 · Powered by Google Gemini',
              style: PageColors.of(context).caption,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openPrivacyPolicy(BuildContext context) async {
    final url = Uri.parse('https://veloraai-app.web.app/privacy');
    final launched = await launchUrl(url, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      _showPrivacyDialog(context);
    }
  }

  void _showPrivacyDialog(BuildContext context) {
    final colors = PageColors.of(context);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Privacy & data', style: colors.heading),
        content: Text(
          'Your Gemini API key is stored locally in device secure storage. '
          'Conversations are saved only on this device.\n\n'
          'Voice audio and text are streamed directly to Google Gemini using '
          'your key—Velora has no intermediary server.',
          style: colors.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.label, required this.children});

  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageSectionLabel(label),
        PagePanel(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var index = 0; index < children.length; index++) ...[
                if (index > 0)
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: 14,
                    endIndent: 14,
                    color: colors.border,
                  ),
                children[index],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Runs a network request against the Gemini API to validate the key.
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
        _result = const ConnectionTestResult(false, 'No API key saved.');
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
      subtitle = result.ok ? 'Connection verified' : 'Connection failed';
      statusColor = result.ok ? AppColors.success : AppColors.error;
    }

    return SettingsTile(
      grouped: true,
      icon: Icons.wifi_tethering_rounded,
      iconSelected: result?.ok == true,
      title: 'Test connection',
      subtitle: subtitle ?? 'Verify API key',
      subtitleMaxLines: 1,
      trailing: _testing
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : result == null
          ? null
          : Icon(
              result.ok ? Icons.check_circle_rounded : Icons.cancel_rounded,
              color: statusColor,
              size: 20,
            ),
      onTap: _testing ? null : _runTest,
    );
  }
}
