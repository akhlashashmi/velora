import 'dart:async';

import 'permission_coordinator.dart';

/// Execution model supported by Gemini Live `functionDeclarations`.
enum ToolBehavior {
  nonBlocking('NON_BLOCKING'),
  blocking('BLOCKING');

  const ToolBehavior(this.wireValue);
  final String wireValue;
}

/// Risk classification used for audit logging, confirmation policies, and UI.
enum ToolSafetyTier {
  readOnly,
  localMutation,
  externalLaunch,
}

/// OS capabilities a tool may depend on before execution.
enum ToolPermission {
  notifications,
  exactAlarms,
  systemClockApp,
}

/// Type-safe JSON Schema definition for a single tool parameter.
class ToolParamSpec {
  final String type; // 'string' | 'integer' | 'number' | 'boolean' | 'array'
  final String description;
  final bool required;
  final List<String>? enumValues;
  final int? minInt;
  final int? maxInt;
  final String? itemType;
  final List<String>? itemEnumValues;

  const ToolParamSpec({
    required this.type,
    required this.description,
    this.required = false,
    this.enumValues,
    this.minInt,
    this.maxInt,
    this.itemType,
    this.itemEnumValues,
  });

  Map<String, dynamic> toSchemaJson() {
    final map = <String, dynamic>{
      'type': type.toUpperCase(),
      'description': description,
      if (enumValues != null) 'enum': enumValues,
    };
    if (type == 'array' && itemType != null) {
      map['items'] = <String, dynamic>{
        'type': itemType!.toUpperCase(),
        if (itemEnumValues != null) 'enum': itemEnumValues,
      };
    }
    return map;
  }
}

/// Wire declaration compiled for `BidiGenerateContent` `setup.tools`.
class ToolDeclaration {
  final String name;
  final String description;
  final ToolBehavior behavior;
  final Map<String, ToolParamSpec> parameters;

  const ToolDeclaration({
    required this.name,
    required this.description,
    required this.behavior,
    required this.parameters,
  });

  Map<String, dynamic> toGeminiJson() {
    final properties = <String, dynamic>{
      for (final entry in parameters.entries)
        entry.key: entry.value.toSchemaJson(),
    };
    final requiredKeys = [
      for (final entry in parameters.entries)
        if (entry.value.required) entry.key,
    ];
    return <String, dynamic>{
      'name': name,
      'description': description,
      'behavior': behavior.wireValue,
      'parameters': <String, dynamic>{
        'type': 'OBJECT',
        'properties': properties,
        if (requiredKeys.isNotEmpty) 'required': requiredKeys,
      },
    };
  }
}

/// Structured result returned by an [AgentTool] back to the ReAct loop & model.
class ToolResult {
  final bool ok;
  final Map<String, dynamic> data;
  final String? errorCode;
  final String? userMessage;
  final bool retryable;
  final String? requiredActionType; // e.g. 'exactAlarmPermission'
  final String? requiredActionLabel;
  final String? uiCardTitle;
  final String? uiCardSubtitle;

  const ToolResult._({
    required this.ok,
    required this.data,
    this.errorCode,
    this.userMessage,
    this.retryable = false,
    this.requiredActionType,
    this.requiredActionLabel,
    this.uiCardTitle,
    this.uiCardSubtitle,
  });

  factory ToolResult.success({
    required Map<String, dynamic> data,
    String? userMessage,
    String? uiCardTitle,
    String? uiCardSubtitle,
  }) {
    return ToolResult._(
      ok: true,
      data: data,
      userMessage: userMessage,
      uiCardTitle: uiCardTitle,
      uiCardSubtitle: uiCardSubtitle,
    );
  }

  factory ToolResult.error({
    required String errorCode,
    required String message,
    bool retryable = false,
    String? hint,
    String? requiredActionType,
    String? requiredActionLabel,
    Map<String, dynamic> data = const {},
    String? uiCardTitle,
    String? uiCardSubtitle,
  }) {
    return ToolResult._(
      ok: false,
      errorCode: errorCode,
      userMessage: message,
      retryable: retryable,
      requiredActionType: requiredActionType,
      requiredActionLabel: requiredActionLabel,
      data: {
        ...data,
        'hint': ?hint,
      },
      uiCardTitle: uiCardTitle,
      uiCardSubtitle: uiCardSubtitle,
    );
  }

  Map<String, dynamic> toResponsePayload() => <String, dynamic>{
        'ok': ok,
        if (userMessage != null) 'message': userMessage,
        if (errorCode != null) 'errorCode': errorCode,
        if (!ok) 'retryable': retryable,
        if (requiredActionType != null)
          'requiredAction': requiredActionType,
        ...data,
      };
}

/// Cooperative cancellation signal propagated through async tool calls.
class CancellationToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final listener in List<void Function()>.from(_listeners)) {
      listener();
    }
    _listeners.clear();
  }

  void addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }
}

/// Immutable per-invocation context passed into [AgentTool.execute].
class AgentContext {
  final DateTime Function() now;
  final CancellationToken cancellationToken;
  final PermissionCoordinator permissionCoordinator;
  final int? conversationId;
  final String personaId;

  const AgentContext({
    required this.now,
    required this.cancellationToken,
    required this.permissionCoordinator,
    this.conversationId,
    this.personaId = 'assistant',
  });
}

class ToolInvocation {
  final String callId;
  final String toolName;
  final Map<String, dynamic> args;
  final int stepNumber;

  const ToolInvocation({
    required this.callId,
    required this.toolName,
    required this.args,
    required this.stepNumber,
  });
}

/// Contract implemented by every plug-and-play agent tool module.
abstract class AgentTool {
  String get name;
  String get displayName;
  String get category;
  String get description;
  ToolBehavior get behavior => ToolBehavior.nonBlocking;
  ToolSafetyTier get safetyTier;
  List<ToolPermission> get requiredPermissions => const [];
  Duration get timeout => const Duration(seconds: 10);
  bool get enabledByDefault => true;
  bool get isSupported => true;
  Map<String, ToolParamSpec> get parameters;

  ToolDeclaration get declaration => ToolDeclaration(
        name: name,
        description: description,
        behavior: behavior,
        parameters: parameters,
      );

  Future<ToolResult> execute(ToolInvocation invocation, AgentContext context);
}
