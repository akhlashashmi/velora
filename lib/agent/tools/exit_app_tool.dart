import '../core/agent_tool.dart';

/// Lightweight callback dispatcher so [ExitAppTool] can end the active session
/// and close the Velora app completely after Velora finishes her goodbye.
class AppExitDispatcher {
  Future<void> Function()? _handler;

  void attach(Future<void> Function()? handler) {
    _handler = handler;
  }

  Future<bool> requestExitApp() async {
    final handler = _handler;
    if (handler == null) return false;
    await handler();
    return true;
  }
}

/// Closes the Velora app completely after ending the live voice session.
///
/// Defaults to requiring confirmation; users can switch it to Auto in
/// Settings -> Agent tools.
class ExitAppTool extends AgentTool {
  ExitAppTool(this._dispatcher);

  final AppExitDispatcher _dispatcher;

  static const String toolName = 'exit_app';

  @override
  String get name => toolName;

  @override
  String get displayName => 'Exit App';

  @override
  String get category => 'session';

  @override
  String get description =>
      'Ends the current voice call and closes the Velora app completely when the user explicitly asks to quit, close, or exit the app.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.localMutation;

  @override
  bool get requiresConfirmation => true;

  @override
  Map<String, ToolParamSpec> get parameters => const {
        'reason': ToolParamSpec(
          type: 'string',
          required: false,
          description: 'Optional brief reason, e.g. "User asked to close the app".',
        ),
      };

  @override
  ToolConfirmationPreview buildConfirmationPreview(
    Map<String, dynamic> validatedArgs,
  ) {
    return const ToolConfirmationPreview(
      title: 'Exit Velora',
      subtitle: 'End the active call and close the app',
      summary: 'Close the Velora app completely',
    );
  }

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final dispatched = await _dispatcher.requestExitApp();
    if (!dispatched) {
      return ToolResult.error(
        errorCode: 'EXIT_UNAVAILABLE',
        message: 'Could not close the app automatically right now.',
      );
    }
    return ToolResult.success(
      data: {'exiting': true},
      userMessage:
          'The Velora app is closing now. If you already said goodbye before calling this tool, do NOT repeat it—remain silent. Otherwise, say one very brief goodbye.',
      uiCardTitle: 'Closing Velora',
      uiCardSubtitle: 'Exiting app after goodbye',
    );
  }
}
