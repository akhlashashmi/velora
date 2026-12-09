import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../agent/agent_providers.dart';
import '../agent/core/agent_tool.dart';
import '../providers/settings_provider.dart';
import '../theme/app_colors.dart';
import '../widgets/app_page.dart';
import '../widgets/settings_tile.dart';

/// Displays registered agent tools, per-tool toggles, and OS permission checks.
class AgentToolsScreen extends ConsumerStatefulWidget {
  const AgentToolsScreen({super.key});

  @override
  ConsumerState<AgentToolsScreen> createState() => _AgentToolsScreenState();
}

class _AgentToolsScreenState extends ConsumerState<AgentToolsScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(_refreshStatus);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshStatus();
    }
  }

  Future<void> _refreshStatus() async {
    await ref.read(reminderRepositoryProvider).activatePendingPermissionReminders();
    ref.invalidate(toolPermissionStatusProvider);
  }

  Future<void> _grantNotifications() async {
    await ref.read(permissionCoordinatorProvider).requestNotificationPermission();
    await _refreshStatus();
  }

  Future<void> _grantExactAlarms() async {
    await ref.read(permissionCoordinatorProvider).requestExactAlarmPermission();
    await _refreshStatus();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final agentEnabled = ref.watch(agentToolsEnabledProvider);
    final disabledIds = ref.watch(disabledToolIdsProvider);
    final tools = ref.watch(toolRegistryProvider).all;
    final permAsync = ref.watch(toolPermissionStatusProvider);

    return AppPage(
      title: 'Agent tools',
      body: ListView(
        padding: AppPage.contentPadding,
        children: [
          PagePanel(
            padding: EdgeInsets.zero,
            child: SettingsTile(
              grouped: true,
              icon: Icons.smart_toy_outlined,
              title: 'Enable voice & chat tools',
              subtitle:
                  'Let Velora set system alarms and manage scheduled reminders',
              trailing: Switch.adaptive(
                value: agentEnabled,
                activeTrackColor: AppColors.primary,
                onChanged: (v) =>
                    ref.read(settingsProvider.notifier).setAgentToolsEnabled(v),
              ),
              onTap: () => ref
                  .read(settingsProvider.notifier)
                  .setAgentToolsEnabled(!agentEnabled),
            ),
          ),
          const SizedBox(height: 20),
          const PageSectionLabel('Device permissions'),
          permAsync.when(
            loading: () => const PagePanel(
              child: Row(
                children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 12),
                  Text('Checking device capabilities…'),
                ],
              ),
            ),
            error: (_, _) => const PagePanel(
              child: Text('Could not inspect device permissions.'),
            ),
            data: (status) {
              if (!status.supported) {
                return PagePanel(
                  child: Text(
                    'Native alarm and reminder permissions apply on Android devices.',
                    style: colors.supporting,
                  ),
                );
              }
              return PagePanel(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    SettingsTile(
                      grouped: true,
                      icon: Icons.notifications_none_rounded,
                      title: 'Notifications',
                      subtitle: status.notificationsGranted
                          ? 'Allowed for scheduled reminder alerts'
                          : 'Required for reminder notifications',
                      trailing: _PermPill(
                        ok: status.notificationsGranted,
                        okLabel: 'Allowed',
                        actionLabel: 'Allow',
                      ),
                      onTap: _grantNotifications,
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
                      icon: Icons.alarm_on_rounded,
                      title: 'Alarms & reminders',
                      subtitle: status.exactAlarmsGranted
                          ? 'Exact scheduling enabled'
                          : 'Tap to grant Android exact alarm access',
                      trailing: _PermPill(
                        ok: status.exactAlarmsGranted,
                        okLabel: 'Allowed',
                        actionLabel: 'Allow',
                      ),
                      onTap: _grantExactAlarms,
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
                      icon: Icons.access_alarm_rounded,
                      title: 'System Clock app',
                      subtitle: status.clockAppAvailable
                          ? 'Compatible system clock installed'
                          : 'No system clock app detected',
                      trailing: _PermPill(
                        ok: status.clockAppAvailable,
                        okLabel: 'Ready',
                        actionLabel: 'Missing',
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 20),
          const PageSectionLabel('Available tools'),
          PagePanel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < tools.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: 14,
                      endIndent: 14,
                      color: colors.border,
                    ),
                  _ToolRow(
                    tool: tools[i],
                    enabled: agentEnabled && !disabledIds.contains(tools[i].name),
                    masterEnabled: agentEnabled,
                    onChanged: (value) => ref
                        .read(settingsProvider.notifier)
                        .setToolEnabled(tools[i].name, value),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ToolRow extends StatelessWidget {
  const _ToolRow({
    required this.tool,
    required this.enabled,
    required this.masterEnabled,
    required this.onChanged,
  });

  final AgentTool tool;
  final bool enabled;
  final bool masterEnabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final tierLabel = switch (tool.safetyTier) {
      ToolSafetyTier.readOnly => 'Read-only',
      ToolSafetyTier.localMutation => 'On-device',
      ToolSafetyTier.externalLaunch => 'System Clock',
    };

    return SettingsTile(
      grouped: true,
      icon: _iconForCategory(tool.category),
      title: tool.displayName,
      subtitle: '$tierLabel · ${tool.description}',
      trailing: Switch.adaptive(
        value: enabled,
        activeTrackColor: AppColors.primary,
        onChanged: masterEnabled ? onChanged : null,
      ),
      onTap: masterEnabled ? () => onChanged(!enabled) : null,
    );
  }

  IconData _iconForCategory(String category) {
    switch (category) {
      case 'system':
        return Icons.alarm_rounded;
      case 'productivity':
        return Icons.event_note_rounded;
      default:
        return Icons.schedule_rounded;
    }
  }
}

class _PermPill extends StatelessWidget {
  const _PermPill({
    required this.ok,
    required this.okLabel,
    required this.actionLabel,
  });

  final bool ok;
  final String okLabel;
  final String actionLabel;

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
        ok ? okLabel : actionLabel,
        style: colors.caption.copyWith(color: fg, fontWeight: FontWeight.w600),
      ),
    );
  }
}
