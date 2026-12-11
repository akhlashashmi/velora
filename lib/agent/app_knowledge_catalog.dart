/// Closed allowlist of safe in-app Velora destinations that the assistant can
/// explain to the user and open via [NavigateToAppScreenTool].
///
/// Security / Play Store guarantee:
/// - Never accepts arbitrary URLs, external intents, or dynamic paths.
/// - Navigation is strictly read-only: opening a screen never mutates any
///   setting, tool toggle, or OS permission on the user's behalf.
enum VeloraScreenId {
  home,
  reminders,
  settings,
  agentTools,
  assistantSetup,
  personas,
  createPersona,
  voice,
  language,
  model,
  theme,
  apiKey,
  logs,
}

class VeloraScreenSpec {
  final VeloraScreenId id;

  /// Canonical wire key used in the `navigate_to_app_screen` tool schema.
  final String key;

  /// Exact GoRouter route in `lib/router.dart`.
  final String route;

  /// Human-readable screen title shown in Velora.
  final String title;

  /// Where the user can find this screen manually in the UI.
  final String locationPath;

  /// Exact controls and settings available on this screen.
  final String summary;

  const VeloraScreenSpec({
    required this.id,
    required this.key,
    required this.route,
    required this.title,
    required this.locationPath,
    required this.summary,
  });
}

/// Authoritative catalog of Velora's screens and settings so the live voice
/// assistant always knows what the app looks like, where each setting lives,
/// and which screen to open when guiding the user.
class AppKnowledgeCatalog {
  AppKnowledgeCatalog._();

  static const List<VeloraScreenSpec> screens = [
    VeloraScreenSpec(
      id: VeloraScreenId.home,
      key: 'home',
      route: '/home',
      title: 'Home (Voice & Chat)',
      locationPath: 'Main screen',
      summary:
          'Live voice orb, mic/hang-up controls, text chat input, and navigation drawer (New chat, Personas, Tasks & Reminders, History, Settings).',
    ),
    VeloraScreenSpec(
      id: VeloraScreenId.reminders,
      key: 'reminders',
      route: '/reminders',
      title: 'Tasks & Reminders',
      locationPath: 'Drawer -> Tasks & Reminders (or Settings -> Tasks & Reminders)',
      summary:
          'Unified list of timed reminders and reference tasks with All/Reminders/Tasks/Done filter chips, floating + button to add items, snooze/complete/delete actions, and top-right shortcut to Agent tools & permissions.',
    ),
    VeloraScreenSpec(
      id: VeloraScreenId.settings,
      key: 'settings',
      route: '/settings',
      title: 'Settings',
      locationPath: 'Drawer -> Settings',
      summary:
          'Main settings hub: Gemini API key, Persona, Live model, Voice, Language, Voice interruption toggle (speak while Velora replies), Appearance, Agent tools & permissions, Tasks & Reminders, App intro, Digital assistant, Diagnostic logs, Privacy & data, and Open-source licenses. Past conversations are accessed from the left side drawer on Home (long-press any chat to delete it).',
    ),
    VeloraScreenSpec(
      id: VeloraScreenId.agentTools,
      key: 'agent_tools',
      route: '/settings/tools',
      title: 'Agent tools & permissions',
      locationPath: 'Settings -> Agent tools & permissions',
      summary:
          'Master "Agent tools" switch, individual per-tool toggles (Web Search, Date & Time, System Alarms, Reminders, End Conversation), and Android permission controls for Notifications and Alarms & reminders (exact alarms).',
    ),
    VeloraScreenSpec(
      id: VeloraScreenId.assistantSetup,
      key: 'assistant_setup',
      route: '/settings/assistant',
      title: 'Digital assistant',
      locationPath: 'Settings -> Digital assistant',
      summary:
          'Set Velora as Android\'s default digital assistant (long-press power button activation) and check/grant Microphone and Notification permissions.',
    ),
    VeloraScreenSpec(
      id: VeloraScreenId.personas,
      key: 'personas',
      route: '/settings/personas',
      title: 'Personas',
      locationPath: 'Drawer -> Personas (or Settings -> Persona)',
      summary:
          'Switch between built-in and custom assistant personas, edit custom personas, or create a new persona.',
    ),
    VeloraScreenSpec(
      id: VeloraScreenId.createPersona,
      key: 'create_persona',
      route: '/settings/personas/create',
      title: 'Create Persona',
      locationPath: 'Personas -> Create new persona',
      summary:
          'Build a custom persona with a custom name, description, response length, and system instructions.',
    ),
    VeloraScreenSpec(
      id: VeloraScreenId.voice,
      key: 'voice',
      route: '/settings/voice',
      title: 'Voice',
      locationPath: 'Settings -> Voice',
      summary:
          'Choose and preview Velora\'s spoken voice profile.',
    ),
    VeloraScreenSpec(
      id: VeloraScreenId.language,
      key: 'language',
      route: '/settings/language',
      title: 'Language',
      locationPath: 'Settings -> Language',
      summary:
          'Select the default spoken language for Velora voice conversations.',
    ),
    VeloraScreenSpec(
      id: VeloraScreenId.model,
      key: 'model',
      route: '/settings/model',
      title: 'Live model',
      locationPath: 'Settings -> Live model',
      summary:
          'Choose the active Gemini Live model used for voice sessions.',
    ),
    VeloraScreenSpec(
      id: VeloraScreenId.theme,
      key: 'theme',
      route: '/settings/theme',
      title: 'Appearance',
      locationPath: 'Settings -> Appearance',
      summary:
          'Switch Velora\'s visual theme between Dark, Light, and System default.',
    ),
    VeloraScreenSpec(
      id: VeloraScreenId.apiKey,
      key: 'api_key',
      route: '/settings/api-key',
      title: 'Gemini API key',
      locationPath: 'Settings -> Gemini API key',
      summary:
          'Enter, update, or test your personal Gemini API key stored locally on device.',
    ),
    VeloraScreenSpec(
      id: VeloraScreenId.logs,
      key: 'logs',
      route: '/settings/logs',
      title: 'Diagnostic logs',
      locationPath: 'Settings -> Diagnostic logs',
      summary:
          'Inspect live connection, audio, and tool diagnostic logs for troubleshooting.',
    ),
  ];

  static final Map<String, VeloraScreenSpec> _byKey = {
    for (final s in screens) s.key: s,
  };

  static List<String> get allowedKeys =>
      screens.map((s) => s.key).toList(growable: false);

  static VeloraScreenSpec? findByKey(String raw) {
    final normalized = raw.trim().toLowerCase().replaceAll('-', '_');
    return _byKey[normalized];
  }

  /// Compact, token-efficient app directory injected into Velora's system prompt.
  static String buildPromptDirectory() {
    final buf = StringBuffer();
    for (final s in screens) {
      buf.writeln('- ${s.key} ("${s.title}", via ${s.locationPath}): ${s.summary}');
    }
    return buf.toString().trimRight();
  }
}
