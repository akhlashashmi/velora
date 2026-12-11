import '../app_knowledge_catalog.dart';
import '../core/agent_tool.dart';

/// Lightweight callback dispatcher so [NavigateToAppScreenTool] can navigate
/// inside Velora (or open Velora to a specific route from the Android Assistant
/// overlay) without creating circular provider dependencies.
class AppNavigationDispatcher {
  Future<bool> Function(VeloraScreenSpec spec)? _handler;

  void attach(Future<bool> Function(VeloraScreenSpec spec)? handler) {
    _handler = handler;
  }

  Future<bool> navigateTo(VeloraScreenSpec spec) async {
    final handler = _handler;
    if (handler == null) return false;
    return handler(spec);
  }
}

/// Always-on, strictly read-only in-app navigation tool.
///
/// Works even when user-controlled Agent Tools are turned OFF so Velora can
/// still guide users to any Velora screen (such as Agent tools & permissions,
/// Voice, Language, or Digital assistant settings). Never mutates any setting,
/// toggle, or OS permission on the user's behalf.
class NavigateToAppScreenTool extends AgentTool {
  NavigateToAppScreenTool(this._dispatcher);

  final AppNavigationDispatcher _dispatcher;

  static const String toolName = 'navigate_to_app_screen';

  @override
  String get name => toolName;

  @override
  String get displayName => 'Open Velora Screen';

  @override
  String get category => 'app_navigation';

  @override
  bool get alwaysAvailable => true;

  @override
  String get description =>
      'Opens a specific built-in screen inside the Velora app (such as Agent tools & permissions, '
      'Settings, Tasks & Reminders, Voice, Language, Personas, Live model, Appearance, Digital assistant, '
      'Gemini API key, Open-source licenses, or Diagnostic logs) so the user can view or change settings themselves. '
      'Strictly read-only: NEVER changes any setting or enables any tool automatically. '
      'Only call when the user asks to go to a screen or agrees to open it.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.readOnly;

  @override
  bool get requiresConfirmation => false;

  @override
  Map<String, ToolParamSpec> get parameters => {
        'screen': ToolParamSpec(
          type: 'string',
          required: true,
          enumValues: AppKnowledgeCatalog.allowedKeys,
          description:
              'Exact Velora screen key from the app directory (e.g. "agent_tools", "settings", "reminders", "voice", "assistant_setup").',
        ),
        'reason': const ToolParamSpec(
          type: 'string',
          required: false,
          description:
              'Optional short explanation for why this screen is being opened (e.g. "To enable Agent Tools").',
        ),
      };

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final rawScreen = (invocation.args['screen'] as String? ?? '').trim();
    final spec = AppKnowledgeCatalog.findByKey(rawScreen);
    if (spec == null) {
      return ToolResult.error(
        errorCode: 'INVALID_SCREEN',
        message:
            'Unknown Velora screen "$rawScreen". Allowed screens: ${AppKnowledgeCatalog.allowedKeys.join(', ')}.',
      );
    }

    final opened = await _dispatcher.navigateTo(spec);
    if (!opened) {
      return ToolResult.error(
        errorCode: 'NAVIGATION_UNAVAILABLE',
        message:
            'Could not open ${spec.title} automatically right now. Guide the user manually via ${spec.locationPath}.',
      );
    }

    return ToolResult.success(
      data: {
        'screen': spec.key,
        'title': spec.title,
        'route': spec.route,
        'locationPath': spec.locationPath,
      },
      userMessage:
          'Scheduled opening ${spec.title} (${spec.locationPath}) immediately after your reply. Tell the user briefly in one short sentence that you are opening it now.',
      uiCardTitle: 'Opening ${spec.title}',
      uiCardSubtitle: spec.locationPath,
    );
  }
}
