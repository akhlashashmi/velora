import 'agent_tool.dart';

/// Deterministic pre-execution validator for incoming model tool arguments.
class SchemaValidator {
  SchemaValidator._();

  /// Validates and coerces [rawArgs] against [specs].
  /// Returns either normalized args or a recoverable [ToolResult] error.
  static ({Map<String, dynamic>? args, ToolResult? error}) validate(
    Map<String, ToolParamSpec> specs,
    Map<String, dynamic> rawArgs,
  ) {
    final normalized = <String, dynamic>{};

    for (final entry in specs.entries) {
      final key = entry.key;
      final spec = entry.value;
      final hasValue = rawArgs.containsKey(key) && rawArgs[key] != null;

      if (!hasValue) {
        if (spec.required) {
          return (
            args: null,
            error: ToolResult.error(
              errorCode: 'INVALID_ARGS',
              retryable: true,
              message: 'Missing required parameter "$key".',
              hint: spec.description,
            ),
          );
        }
        continue;
      }

      final result = _coerceAndValidate(key, spec, rawArgs[key]);
      if (result.error != null) {
        return (args: null, error: result.error);
      }
      normalized[key] = result.value;
    }

    return (args: normalized, error: null);
  }

  static ({dynamic value, ToolResult? error}) _coerceAndValidate(
    String key,
    ToolParamSpec spec,
    dynamic raw,
  ) {
    switch (spec.type) {
      case 'string':
        if (raw is! String) {
          return (
            value: null,
            error: _invalidType(key, 'string', spec.description),
          );
        }
        final trimmed = raw.trim();
        if (spec.required && trimmed.isEmpty) {
          return (
            value: null,
            error: ToolResult.error(
              errorCode: 'INVALID_ARGS',
              retryable: true,
              message: 'Parameter "$key" cannot be empty.',
              hint: spec.description,
            ),
          );
        }
        if (spec.enumValues != null && !spec.enumValues!.contains(trimmed)) {
          return (
            value: null,
            error: ToolResult.error(
              errorCode: 'INVALID_ARGS',
              retryable: true,
              message:
                  'Parameter "$key" must be one of: ${spec.enumValues!.join(", ")}.',
            ),
          );
        }
        return (value: trimmed, error: null);

      case 'integer':
        final int? parsed;
        if (raw is int) {
          parsed = raw;
        } else if (raw is double && raw == raw.roundToDouble()) {
          parsed = raw.toInt();
        } else if (raw is String) {
          parsed = int.tryParse(raw.trim());
        } else {
          parsed = null;
        }
        if (parsed == null) {
          return (
            value: null,
            error: _invalidType(key, 'integer', spec.description),
          );
        }
        if (spec.minInt != null && parsed < spec.minInt!) {
          return (
            value: null,
            error: ToolResult.error(
              errorCode: 'INVALID_ARGS',
              retryable: true,
              message: 'Parameter "$key" must be >= ${spec.minInt}.',
            ),
          );
        }
        if (spec.maxInt != null && parsed > spec.maxInt!) {
          return (
            value: null,
            error: ToolResult.error(
              errorCode: 'INVALID_ARGS',
              retryable: true,
              message: 'Parameter "$key" must be <= ${spec.maxInt}.',
            ),
          );
        }
        return (value: parsed, error: null);

      case 'number':
        final num? parsed = raw is num
            ? raw
            : (raw is String ? num.tryParse(raw.trim()) : null);
        if (parsed == null) {
          return (
            value: null,
            error: _invalidType(key, 'number', spec.description),
          );
        }
        return (value: parsed.toDouble(), error: null);

      case 'boolean':
        if (raw is bool) return (value: raw, error: null);
        if (raw is String) {
          final lower = raw.trim().toLowerCase();
          if (lower == 'true') return (value: true, error: null);
          if (lower == 'false') return (value: false, error: null);
        }
        return (
          value: null,
          error: _invalidType(key, 'boolean', spec.description),
        );

      case 'array':
        if (raw is! List) {
          return (
            value: null,
            error: _invalidType(key, 'array', spec.description),
          );
        }
        final out = <dynamic>[];
        for (final item in raw) {
          if (spec.itemType == 'string') {
            if (item is! String) {
              return (
                value: null,
                error: ToolResult.error(
                  errorCode: 'INVALID_ARGS',
                  retryable: true,
                  message: 'Every element in "$key" must be a string.',
                ),
              );
            }
            final trimmed = item.trim();
            if (spec.itemEnumValues != null &&
                !spec.itemEnumValues!.contains(trimmed)) {
              return (
                value: null,
                error: ToolResult.error(
                  errorCode: 'INVALID_ARGS',
                  retryable: true,
                  message:
                      'Invalid value "$trimmed" in "$key". Allowed: ${spec.itemEnumValues!.join(", ")}.',
                ),
              );
            }
            out.add(trimmed);
          } else {
            out.add(item);
          }
        }
        return (value: out, error: null);

      default:
        return (value: raw, error: null);
    }
  }

  static ToolResult _invalidType(String key, String expected, String hint) {
    return ToolResult.error(
      errorCode: 'INVALID_ARGS',
      retryable: true,
      message: 'Parameter "$key" must be a $expected.',
      hint: hint,
    );
  }
}
