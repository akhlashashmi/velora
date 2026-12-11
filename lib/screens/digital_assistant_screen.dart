import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../agent/agent_providers.dart';
import '../providers/settings_provider.dart';
import '../services/assistant_service.dart';
import '../theme/app_colors.dart';
import '../widgets/app_action_button.dart';
import '../widgets/app_page.dart';
import '../widgets/settings_tile.dart';

class DigitalAssistantScreen extends ConsumerStatefulWidget {
  const DigitalAssistantScreen({super.key, this.statusLoader});

  final Future<AssistantStatus> Function()? statusLoader;

  @override
  ConsumerState<DigitalAssistantScreen> createState() =>
      _DigitalAssistantScreenState();
}

class _DigitalAssistantScreenState extends ConsumerState<DigitalAssistantScreen>
    with WidgetsBindingObserver {
  AssistantStatus? _status;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
    }
  }

  Future<void> _refresh() async {
    final loader = widget.statusLoader ?? AssistantService.getStatus;
    final status = await loader();
    if (!mounted) return;
    setState(() {
      _status = status;
      _loading = false;
    });
  }

  Future<void> _openAssistantSettings() async {
    await AssistantService.openAssistantSettings();
    await _refresh();
  }

  Future<void> _requestDefault() async {
    await AssistantService.requestDefaultAssistant();
    await _refresh();
  }

  Future<void> _requestMicrophone() async {
    await AssistantService.requestMicrophonePermission();
    await _refresh();
  }

  Future<void> _requestExactAlarms() async {
    await ref.read(permissionCoordinatorProvider).requestExactAlarmPermission();
    await ref.read(reminderRepositoryProvider).activatePendingPermissionReminders();
    ref.invalidate(toolPermissionStatusProvider);
  }

  Future<void> _requestNotifications() async {
    final granted = await AssistantService.requestNotificationPermission();
    if (!granted) {
      await AssistantService.openAppNotificationSettings();
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final apiKey = (ref.watch(apiKeyProvider) ?? '').trim();
    final status = _status;

    Widget body;
    if (_loading && status == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (status == null || !status.supported) {
      body = Center(
        child: Padding(
          padding: AppPage.contentPadding,
          child: PageMessage(
            icon: Icons.assistant_outlined,
            title: 'Android only',
            message:
                'System digital assistant integration is only available on Android devices.',
          ),
        ),
      );
    } else {
      body = ListView(
        padding: AppPage.contentPadding,
        children: [
          PagePanel(
            selected: status.isReady && apiKey.isNotEmpty,
            child: Row(
              children: [
                PageIcon(
                  status.isReady && apiKey.isNotEmpty
                      ? Icons.check_circle_outline_rounded
                      : Icons.assistant_outlined,
                  selected: status.isReady && apiKey.isNotEmpty,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        status.isReady && apiKey.isNotEmpty
                            ? 'Ready as your assistant'
                            : 'Setup needed',
                        style: colors.label,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        status.isReady && apiKey.isNotEmpty
                            ? 'Hold the power button or swipe from a corner to talk to Velora.'
                            : 'Complete the checks below so Velora can answer assistant gestures.',
                        style: colors.supporting,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const PageSectionLabel('System checks'),
          PagePanel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                SettingsTile(
                  grouped: true,
                  icon: Icons.assistant_outlined,
                  iconSelected: status.isDefaultAssistant,
                  title: 'Default digital assistant',
                  subtitle: status.isDefaultAssistant
                      ? 'Active system assistant'
                      : 'Tap to set as default',
                  subtitleMaxLines: 1,
                  trailing: _StatusBadge(
                    ok: status.isDefaultAssistant,
                    okLabel: 'Default',
                    pendingLabel: 'Not set',
                  ),
                  onTap: _openAssistantSettings,
                ),
                Divider(
                  height: 1,
                  thickness: 1,
                  indent: 14,
                  endIndent: 14,
                  color: colors.border,
                ),
                SettingsTile(
                  grouped: true,
                  icon: Icons.mic_none_rounded,
                  iconSelected: status.microphoneGranted,
                  title: 'Microphone access',
                  subtitle: status.microphoneGranted
                      ? 'Allowed for voice input'
                      : 'Required for voice input',
                  subtitleMaxLines: 1,
                  trailing: _StatusBadge(
                    ok: status.microphoneGranted,
                    okLabel: 'Allowed',
                    pendingLabel: 'Allow',
                  ),
                  onTap: _requestMicrophone,
                ),
                Divider(
                  height: 1,
                  thickness: 1,
                  indent: 14,
                  endIndent: 14,
                  color: colors.border,
                ),
                SettingsTile(
                  grouped: true,
                  icon: Icons.notifications_none_rounded,
                  iconSelected: status.notificationsEnabled,
                  title: 'Notifications',
                  subtitle: status.notificationsEnabled
                      ? 'Enabled for background alerts'
                      : 'Required for background alerts',
                  subtitleMaxLines: 1,
                  trailing: _StatusBadge(
                    ok: status.notificationsEnabled,
                    okLabel: 'Enabled',
                    pendingLabel: 'Enable',
                  ),
                  onTap: _requestNotifications,
                ),
                Divider(
                  height: 1,
                  thickness: 1,
                  indent: 14,
                  endIndent: 14,
                  color: colors.border,
                ),
                Builder(
                  builder: (context) {
                    final exactGranted =
                        ref.watch(toolPermissionStatusProvider).value?.exactAlarmsGranted ??
                        false;
                    return SettingsTile(
                      grouped: true,
                      icon: Icons.alarm_on_rounded,
                      iconSelected: exactGranted,
                      title: 'Alarms & reminders',
                      subtitle: exactGranted
                          ? 'Exact scheduling enabled'
                          : 'Tap to allow exact alarms',
                      subtitleMaxLines: 1,
                      trailing: _StatusBadge(
                        ok: exactGranted,
                        okLabel: 'Allowed',
                        pendingLabel: 'Allow',
                      ),
                      onTap: _requestExactAlarms,
                    );
                  },
                ),
                Divider(
                  height: 1,
                  thickness: 1,
                  indent: 14,
                  endIndent: 14,
                  color: colors.border,
                ),
                SettingsTile(
                  grouped: true,
                  icon: Icons.key_rounded,
                  iconSelected: apiKey.isNotEmpty,
                  title: 'Gemini API key',
                  subtitle: apiKey.isNotEmpty
                      ? 'API key configured'
                      : 'Add your key to connect',
                  subtitleMaxLines: 1,
                  trailing: _StatusBadge(
                    ok: apiKey.isNotEmpty,
                    okLabel: 'Ready',
                    pendingLabel: 'Add key',
                  ),
                  onTap: () => context.push('/settings/api-key'),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return AppPage(
      title: 'Digital assistant',
      footer: status != null && status.supported && !status.isDefaultAssistant
          ? AppActionButton(
              onPressed: _requestDefault,
              label: 'Set Velora as default',
            )
          : null,
      body: body,
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({
    required this.ok,
    required this.okLabel,
    required this.pendingLabel,
  });

  final bool ok;
  final String okLabel;
  final String pendingLabel;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final bg = ok ? AppColors.success.withValues(alpha: 0.16) : colors.inset;
    final fg = ok ? AppColors.success : colors.accent;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: ok ? AppColors.success.withValues(alpha: 0.35) : colors.border,
        ),
      ),
      child: Text(
        ok ? okLabel : pendingLabel,
        style: colors.caption.copyWith(color: fg, fontWeight: FontWeight.w600),
      ),
    );
  }
}
