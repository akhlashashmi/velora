import 'agent_orchestrator.dart';
import 'agent_tool.dart';

/// Central modular catalog of agent capabilities.
///
/// New tools register here by category and are automatically compiled into
/// Gemini Live `setup.tools` and surfaced in the Tools settings UI.
class ToolRegistry {
  final Map<String, AgentTool> _tools = {};

  void register(AgentTool tool) {
    _tools[tool.name] = tool;
  }

  void registerAll(Iterable<AgentTool> tools) {
    for (final tool in tools) {
      register(tool);
    }
  }

  AgentTool? get(String name) => _tools[name];

  List<AgentTool> get all => List.unmodifiable(_tools.values);

  /// Tools that appear in the user-facing Agent Tools settings screen.
  List<AgentTool> get userConfigurableTools => _tools.values
      .where((tool) => !tool.alwaysAvailable)
      .toList(growable: false);

  bool isToolEnabled(
    String toolName, {
    required bool agentEnabled,
    required Set<String> disabledToolIds,
  }) {
    final tool = _tools[toolName];
    if (tool == null || !tool.isSupported) return false;
    if (tool.alwaysAvailable) return true;
    return agentEnabled && !disabledToolIds.contains(tool.name);
  }

  List<AgentTool> activeTools({
    bool agentEnabled = true,
    Set<String> disabledToolIds = const {},
  }) {
    return _tools.values
        .where(
          (tool) =>
              tool.isSupported &&
              (tool.alwaysAvailable ||
                  (agentEnabled && !disabledToolIds.contains(tool.name))),
        )
        .toList(growable: false);
  }

  List<Map<String, dynamic>> buildFunctionDeclarations({
    bool agentEnabled = true,
    Set<String> disabledToolIds = const {},
  }) {
    final active = activeTools(
      agentEnabled: agentEnabled,
      disabledToolIds: disabledToolIds,
    );
    final hasConfirmationTools = active.any((t) => t.requiresConfirmation);
    return [
      for (final tool in active) tool.declaration.toGeminiJson(),
      if (hasConfirmationTools) ...AgentOrchestrator.confirmationToolDeclarations,
    ];
  }
}
