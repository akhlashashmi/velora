import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    await ref.read(reminderRepositoryProvider).reconcileWithNativeStorage();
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

  Future<void> _grantContacts() async {
    await ref.read(permissionCoordinatorProvider).requestContactsPermission();
    await _refreshStatus();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final agentEnabled = ref.watch(agentToolsEnabledProvider);
    final disabledIds = ref.watch(disabledToolIdsProvider);
    final confirmOverrides = ref.watch(toolConfirmationOverridesProvider);
    final tools = ref.watch(toolRegistryProvider).userConfigurableTools;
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
              iconSelected: agentEnabled,
              title: 'Enable voice & chat tools',
              subtitle:
                  'Search the web, set alarms, manage reminders, and control calls',
              subtitleMaxLines: 2,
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
                      iconSelected: status.notificationsGranted,
                      title: 'Notifications',
                      subtitle: status.notificationsGranted
                          ? 'Enabled for reminder alerts'
                          : 'Required for reminder alerts',
                      subtitleMaxLines: 1,
                      trailing: _PermPill(
                        ok: status.notificationsGranted,
                        okLabel: 'Allowed',
                        actionLabel: 'Allow',
                      ),
                      onTap: _grantNotifications,
                    ),
                    _PanelDivider(color: colors.border),
                    SettingsTile(
                      grouped: true,
                      icon: Icons.alarm_on_rounded,
                      iconSelected: status.exactAlarmsGranted,
                      title: 'Alarms & reminders',
                      subtitle: status.exactAlarmsGranted
                          ? 'Exact scheduling enabled'
                          : 'Tap to allow exact alarms',
                      subtitleMaxLines: 1,
                      trailing: _PermPill(
                        ok: status.exactAlarmsGranted,
                        okLabel: 'Allowed',
                        actionLabel: 'Allow',
                      ),
                      onTap: _grantExactAlarms,
                    ),
                    _PanelDivider(color: colors.border),
                    SettingsTile(
                      grouped: true,
                      icon: Icons.access_alarm_rounded,
                      iconSelected: status.clockAppAvailable,
                      title: 'System Clock app',
                      subtitle: status.clockAppAvailable
                          ? 'System clock app ready'
                          : 'No system clock app found',
                      subtitleMaxLines: 1,
                      trailing: _PermPill(
                        ok: status.clockAppAvailable,
                        okLabel: 'Ready',
                        actionLabel: 'Missing',
                      ),
                    ),
                    _PanelDivider(color: colors.border),
                    SettingsTile(
                      grouped: true,
                      icon: Icons.contacts_outlined,
                      iconSelected: status.contactsGranted,
                      title: 'Contacts',
                      subtitle: status.contactsGranted
                          ? 'Allowed for contact lookup'
                          : 'Optional for calling by name',
                      subtitleMaxLines: 1,
                      trailing: _PermPill(
                        ok: status.contactsGranted,
                        okLabel: 'Allowed',
                        actionLabel: 'Allow',
                      ),
                      onTap: _grantContacts,
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 20),
          const PageSectionLabel('Available tools'),
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
            child: Text(
              'Tap Confirms or Auto on an action tool to choose whether Velora asks first.',
              style: colors.caption,
            ),
          ),
          PagePanel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < tools.length; i++) ...[
                  if (i > 0) _PanelDivider(color: colors.border),
                  Builder(
                    builder: (_) {
                      final tool = tools[i];
                      final isConfigurable =
                          tool.safetyTier != ToolSafetyTier.readOnly;
                      final confirmsFirst = isConfigurable
                          ? (confirmOverrides[tool.name] ??
                                tool.requiresConfirmation)
                          : false;
                      return _ToolRow(
                        icon: _iconForTool(tool),
                        title: tool.displayName,
                        subtitle: _shortSubtitleForTool(tool),
                        badgeLabel: confirmsFirst ? 'Confirms' : 'Auto',
                        confirmsFirst: confirmsFirst,
                        canToggleConfirmation: isConfigurable,
                        enabled: agentEnabled && !disabledIds.contains(tool.name),
                        masterEnabled: agentEnabled,
                        onChanged: (value) => ref
                            .read(settingsProvider.notifier)
                            .setToolEnabled(tool.name, value),
                        onToggleConfirmation: isConfigurable
                            ? () {
                                HapticFeedback.selectionClick();
                                ref
                                    .read(settingsProvider.notifier)
                                    .setToolRequiresConfirmation(
                                      tool.name,
                                      !confirmsFirst,
                                    );
                              }
                            : null,
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  static IconData _iconForTool(AgentTool tool) {
    switch (tool.name) {
      case 'web_search':
        return Icons.travel_explore_rounded;
      case 'get_current_datetime':
        return Icons.schedule_rounded;
      case 'set_system_alarm':
        return Icons.alarm_add_rounded;
      case 'open_system_alarms':
        return Icons.alarm_rounded;
      case 'create_reminder':
        return Icons.add_task_rounded;
      case 'list_reminders':
        return Icons.checklist_rounded;
      case 'update_reminder':
        return Icons.edit_calendar_rounded;
      case 'complete_reminder':
        return Icons.task_alt_rounded;
      case 'delete_reminder':
        return Icons.delete_outline_rounded;
      case 'search_contacts':
        return Icons.person_search_rounded;
      case 'call_contact':
        return Icons.call_rounded;
      case 'send_whatsapp':
        return Icons.chat_rounded;
      case 'send_sms':
        return Icons.sms_outlined;
      case 'send_email':
        return Icons.mail_outline_rounded;
      case 'end_conversation':
        return Icons.call_end_rounded;
      case 'exit_app':
        return Icons.power_settings_new_rounded;
      default:
        return Icons.extension_outlined;
    }
  }

  static String _shortSubtitleForTool(AgentTool tool) {
    switch (tool.name) {
      case 'web_search':
        return 'Searches free public web sources for live facts & info';
      case 'get_current_datetime':
        return 'Reads local device date, time, and current timezone';
      case 'set_system_alarm':
        return 'Creates a new alarm directly in your Android Clock app';
      case 'open_system_alarms':
        return 'Opens your Android Clock app to view saved alarms';
      case 'create_reminder':
        return 'Saves a task or schedules a timed reminder alert';
      case 'list_reminders':
        return 'Reads your saved tasks and upcoming timed reminders';
      case 'update_reminder':
        return 'Changes title, due time, notes, or repeat schedule';
      case 'complete_reminder':
        return 'Marks a task or reminder done and stops its alerts';
      case 'delete_reminder':
        return 'Removes a saved task or reminder permanently';
      case 'search_contacts':
        return 'Finds matching phone numbers or emails on this device';
      case 'call_contact':
        return 'Opens your Phone dialer pre-filled and ready to call';
      case 'send_whatsapp':
        return 'Opens WhatsApp with your drafted message ready to send';
      case 'send_sms':
        return 'Opens Messages with your drafted text ready to send';
      case 'send_email':
        return 'Opens your Email app with subject and body pre-filled';
      case 'end_conversation':
        return 'Ends the active voice call when you say goodbye';
      case 'exit_app':
        return 'Ends the live session and closes the Velora app';
      default:
        return tool.description;
    }
  }
}

class _PanelDivider extends StatelessWidget {
  const _PanelDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 1,
      indent: 14,
      endIndent: 14,
      color: color,
    );
  }
}

class _ToolRow extends StatelessWidget {
  const _ToolRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.badgeLabel,
    required this.confirmsFirst,
    required this.canToggleConfirmation,
    required this.enabled,
    required this.masterEnabled,
    required this.onChanged,
    this.onToggleConfirmation,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String badgeLabel;
  final bool confirmsFirst;
  final bool canToggleConfirmation;
  final bool enabled;
  final bool masterEnabled;
  final ValueChanged<bool> onChanged;
  final VoidCallback? onToggleConfirmation;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final dimmed = !masterEnabled;

    return InkWell(
      onTap: masterEnabled ? () => onChanged(!enabled) : null,
      child: Opacity(
        opacity: dimmed ? 0.52 : 1.0,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              PageIcon(icon, selected: enabled),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: colors.label,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Material(
                          color: confirmsFirst
                              ? colors.accent.withValues(alpha: 0.14)
                              : colors.inset,
                          shape: StadiumBorder(
                            side: BorderSide(
                              color: confirmsFirst
                                  ? colors.accent.withValues(alpha: 0.34)
                                  : colors.border,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: (masterEnabled && enabled && canToggleConfirmation)
                                ? onToggleConfirmation
                                : null,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2.5,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    badgeLabel,
                                    style: colors.caption.copyWith(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: confirmsFirst
                                          ? colors.accent
                                          : colors.muted,
                                    ),
                                  ),
                                  if (canToggleConfirmation) ...[
                                    const SizedBox(width: 3),
                                    Icon(
                                      Icons.swap_horiz_rounded,
                                      size: 11,
                                      color: confirmsFirst
                                          ? colors.accent
                                          : colors.muted,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: colors.supporting,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Switch.adaptive(
                value: enabled,
                activeTrackColor: AppColors.primary,
                onChanged: masterEnabled ? onChanged : null,
              ),
            ],
          ),
        ),
      ),
    );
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
