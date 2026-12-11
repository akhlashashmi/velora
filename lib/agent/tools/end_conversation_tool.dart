import '../core/agent_tool.dart';

/// Lightweight callback dispatcher so [EndConversationTool] can trigger a
/// graceful voice-call disconnect on the active session without circular
/// provider dependencies.
class EndCallDispatcher {
  Future<void> Function()? _handler;

  void attach(Future<void> Function()? handler) {
    _handler = handler;
  }

  Future<bool> requestEndCall() async {
    final handler = _handler;
    if (handler == null) return false;
    await handler();
    return true;
  }
}

/// Confirmation-gated tool that cleanly ends the current live Velora voice call
/// after the user says goodbye or asks to hang up and confirms.
class EndConversationTool extends AgentTool {
  EndConversationTool(this._dispatcher);

  final EndCallDispatcher _dispatcher;

  @override
  String get name => 'end_conversation';

  @override
  String get displayName => 'End Conversation';

  @override
  String get category => 'session';

  @override
  String get description =>
      'Ends the current live voice call cleanly when the user says goodbye or asks to hang up. '
      'Runs automatically by default unless the user enabled confirmation in Settings -> Agent tools.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.localMutation;

  @override
  bool get requiresConfirmation => false;

  @override
  Map<String, ToolParamSpec> get parameters => const {
        'reason': ToolParamSpec(
          type: 'string',
          required: false,
          description: 'Optional brief reason, e.g. "User said goodbye".',
        ),
      };

  @override
  ToolConfirmationPreview buildConfirmationPreview(
    Map<String, dynamic> validatedArgs,
  ) {
    return const ToolConfirmationPreview(
      title: 'End voice call',
      subtitle: 'Disconnect the active Velora session',
      summary: 'End the current voice conversation',
    );
  }

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final dispatched = await _dispatcher.requestEndCall();
    if (!dispatched) {
      return ToolResult.error(
        errorCode: 'NO_ACTIVE_CALL',
        message: 'There is no active voice call to end right now.',
      );
    }
    return ToolResult.success(
      data: {'ending': true},
      userMessage:
          'The voice call is disconnecting now. If you already said goodbye before calling this tool, do NOT repeat it—remain silent. Otherwise, say one very brief goodbye.',
      uiCardTitle: 'Ending call',
      uiCardSubtitle: 'Disconnecting after goodbye',
    );
  }
}
