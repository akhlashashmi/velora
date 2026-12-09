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

  List<AgentTool> activeTools({
    bool agentEnabled = true,
    Set<String> disabledToolIds = const {},
  }) {
    if (!agentEnabled) return const [];
    return _tools.values
        .where(
          (tool) => tool.isSupported && !disabledToolIds.contains(tool.name),
        )
        .toList(growable: false);
  }

  List<Map<String, dynamic>> buildFunctionDeclarations({
    bool agentEnabled = true,
    Set<String> disabledToolIds = const {},
  }) {
    return [
      for (final tool in activeTools(
        agentEnabled: agentEnabled,
        disabledToolIds: disabledToolIds,
      ))
        tool.declaration.toGeminiJson(),
    ];
  }
}
