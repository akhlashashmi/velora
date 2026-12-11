import '../core/agent_tool.dart';

/// Shared helper to resolve a contact name into a phone number or email address
/// with strict privacy and ambiguity protection.
class _ContactResolution {
  const _ContactResolution({
    this.resolvedName,
    this.resolvedValue,
    this.errorResult,
  });

  final String? resolvedName;
  final String? resolvedValue;
  final ToolResult? errorResult;
}

Future<_ContactResolution> _resolveContactTarget({
  required AgentContext context,
  required String? rawContactName,
  required String? rawDirectValue,
  required bool needEmail,
}) async {
  final direct = rawDirectValue?.trim() ?? '';
  final name = rawContactName?.trim() ?? '';

  if (direct.isNotEmpty) {
    return _ContactResolution(
      resolvedName: name.isNotEmpty ? name : direct,
      resolvedValue: direct,
    );
  }

  if (name.isEmpty) {
    return _ContactResolution(
      errorResult: ToolResult.error(
        errorCode: 'MISSING_RECIPIENT',
        message: needEmail
            ? 'Please specify either a contact name or an email address.'
            : 'Please specify either a contact name or a phone number.',
      ),
    );
  }

  final permBlocked = await context.permissionCoordinator.checkPermissions(const [
    ToolPermission.contacts,
  ]);
  if (permBlocked != null) {
    return _ContactResolution(errorResult: permBlocked);
  }

  final matches = await context.permissionCoordinator.bridge.searchContacts(name, limit: 5);
  if (matches.isEmpty) {
    return _ContactResolution(
      errorResult: ToolResult.error(
        errorCode: 'CONTACT_NOT_FOUND',
        message: 'No contact matching "$name" was found on this device.',
        hint:
            'Tell the user you could not find "$name" in their contacts and ask for the ${needEmail ? 'email address' : 'phone number'} or another name.',
      ),
    );
  }

  final usable = <Map<String, dynamic>>[];
  for (final m in matches) {
    final list = needEmail
        ? (m['emails'] as List<dynamic>? ?? const [])
        : (m['phones'] as List<dynamic>? ?? const []);
    if (list.isNotEmpty) usable.add(m);
  }

  if (usable.isEmpty) {
    return _ContactResolution(
      errorResult: ToolResult.error(
        errorCode: needEmail ? 'NO_EMAIL_ON_CONTACT' : 'NO_PHONE_ON_CONTACT',
        message:
            'Found "$name" in contacts, but no ${needEmail ? 'email address' : 'phone number'} is saved for them.',
        hint:
            'Let the user know the contact has no saved ${needEmail ? 'email address' : 'phone number'} and ask them to provide it.',
      ),
    );
  }

  // If multiple distinct contacts match (and first isn't an exact single match),
  // ask the user to disambiguate before opening any app.
  final exactMatches = usable
      .where((c) =>
          (c['name'] as String? ?? '').trim().toLowerCase() ==
              name.toLowerCase() ||
          (c['nickname'] as String? ?? '').trim().toLowerCase() ==
              name.toLowerCase())
      .toList();

  final chosen = exactMatches.length == 1
      ? exactMatches.first
      : (usable.length == 1 ? usable.first : null);

  if (chosen == null) {
    final summary = usable
        .map((c) {
          final cName = c['name'] as String? ?? 'Unknown';
          final values = needEmail
              ? (c['emails'] as List<dynamic>)
                    .map((e) => (e as Map)['address'])
                    .join(', ')
              : (c['phones'] as List<dynamic>)
                    .map((p) => (p as Map)['number'])
                    .join(', ');
          return '$cName ($values)';
        })
        .join('; ');
    return _ContactResolution(
      errorResult: ToolResult.error(
        errorCode: 'AMBIGUOUS_CONTACT',
        message: 'Multiple contacts match "$name": $summary.',
        hint:
            'Ask the user which contact they meant before calling or messaging, then call the tool again with the exact phone number or email.',
      ),
    );
  }

  final chosenName = chosen['name'] as String? ?? name;
  final items = needEmail
      ? (chosen['emails'] as List<dynamic>)
      : (chosen['phones'] as List<dynamic>);
  final first = items.first as Map;
  final value = (needEmail ? first['address'] : first['number']) as String? ?? '';

  return _ContactResolution(
    resolvedName: chosenName,
    resolvedValue: value,
  );
}

/// Privacy-first contact search tool (returns top 5 matching contacts only).
class SearchContactsTool extends AgentTool {
  @override
  String get name => 'search_contacts';

  @override
  String get displayName => 'Search Contacts';

  @override
  String get category => 'communication';

  @override
  String get description =>
      'Searches the user\'s on-device contacts by name, nickname (like "Mom"), or phone digits and returns up to 5 matching contacts with their phone numbers and email addresses.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.readOnly;

  @override
  List<ToolPermission> get requiredPermissions => const [
    ToolPermission.contacts,
  ];

  @override
  Map<String, ToolParamSpec> get parameters => const {
    'query': ToolParamSpec(
      type: 'string',
      required: true,
      description: 'Contact name, nickname, or partial phone number to search.',
    ),
  };

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final query = (invocation.args['query'] as String? ?? '').trim();
    if (query.isEmpty) {
      return ToolResult.error(
        errorCode: 'INVALID_QUERY',
        message: 'Please provide a contact name or number to search.',
      );
    }

    final matches = await context.permissionCoordinator.bridge.searchContacts(query, limit: 5);
    if (matches.isEmpty) {
      return ToolResult.success(
        data: {'query': query, 'count': 0, 'contacts': const <dynamic>[]},
        userMessage: 'No contacts matching "$query" were found.',
        uiCardTitle: 'No contact found',
        uiCardSubtitle: query,
      );
    }

    final names = matches
        .map((m) => m['name'] as String? ?? '')
        .where((s) => s.isNotEmpty)
        .join(', ');

    return ToolResult.success(
      data: {'query': query, 'count': matches.length, 'contacts': matches},
      userMessage: 'Found ${matches.length} contact(s): $names.',
      uiCardTitle: matches.length == 1
          ? (matches.first['name'] as String? ?? 'Contact found')
          : '${matches.length} contacts matched',
      uiCardSubtitle: names,
    );
  }
}

/// Opens the Android Phone dialer pre-filled with a contact's number.
class CallContactTool extends AgentTool {
  @override
  String get name => 'call_contact';

  @override
  String get displayName => 'Phone Call';

  @override
  String get category => 'communication';

  @override
  String get description =>
      'Looks up a contact (if given by name like "Mom") and opens the Android Phone dialer pre-filled with their number so the user can tap to call.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.localMutation;

  @override
  bool get requiresConfirmation => true;

  @override
  Map<String, ToolParamSpec> get parameters => const {
    'contact_name': ToolParamSpec(
      type: 'string',
      required: false,
      description: 'Name or nickname of the person to call (e.g. "Mom").',
    ),
    'phone_number': ToolParamSpec(
      type: 'string',
      required: false,
      description: 'Direct phone number to dial if already known.',
    ),
  };

  @override
  ToolConfirmationPreview buildConfirmationPreview(
    Map<String, dynamic> validatedArgs,
  ) {
    final name = (validatedArgs['contact_name'] as String? ?? '').trim();
    final phone = (validatedArgs['phone_number'] as String? ?? '').trim();
    final target = name.isNotEmpty ? name : phone;
    return ToolConfirmationPreview(
      title: 'Call ${target.isNotEmpty ? target : 'contact'}',
      subtitle: phone.isNotEmpty && name.isNotEmpty
          ? 'Open Phone dialer with $phone'
          : 'Open Phone dialer ready to call',
      summary: 'Open Phone dialer for ${target.isNotEmpty ? target : 'contact'}',
    );
  }

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final resolved = await _resolveContactTarget(
      context: context,
      rawContactName: invocation.args['contact_name'] as String?,
      rawDirectValue: invocation.args['phone_number'] as String?,
      needEmail: false,
    );
    if (resolved.errorResult != null) return resolved.errorResult!;

    final outcome = await context.permissionCoordinator.bridge.openDialer(
      resolved.resolvedValue!,
    );
    if (!outcome.ok) {
      return ToolResult.error(
        errorCode: outcome.errorCode ?? 'DIAL_FAILED',
        message: outcome.message,
      );
    }

    final displayName = resolved.resolvedName ?? resolved.resolvedValue!;
    return ToolResult.success(
      data: {
        'contact': displayName,
        'phone_number': resolved.resolvedValue,
      },
      userMessage:
          'Opened your Phone dialer with $displayName (${resolved.resolvedValue}) ready to call.',
      uiCardTitle: 'Dialer opened',
      uiCardSubtitle: '$displayName · ${resolved.resolvedValue}',
    );
  }
}

/// Opens WhatsApp pre-filled with a drafted message ready to tap Send.
class SendWhatsAppTool extends AgentTool {
  @override
  String get name => 'send_whatsapp';

  @override
  String get displayName => 'WhatsApp Message';

  @override
  String get category => 'communication';

  @override
  String get description =>
      'Drafts a WhatsApp message and opens the recipient\'s WhatsApp chat pre-filled and ready for the user to tap Send.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.localMutation;

  @override
  bool get requiresConfirmation => true;

  @override
  Map<String, ToolParamSpec> get parameters => const {
    'contact_name': ToolParamSpec(
      type: 'string',
      required: false,
      description: 'Name or nickname of the recipient (e.g. "Ali", "Mom").',
    ),
    'phone_number': ToolParamSpec(
      type: 'string',
      required: false,
      description: 'Recipient phone number if already known.',
    ),
    'message': ToolParamSpec(
      type: 'string',
      required: true,
      description: 'Message text to pre-fill in WhatsApp.',
    ),
  };

  @override
  ToolConfirmationPreview buildConfirmationPreview(
    Map<String, dynamic> validatedArgs,
  ) {
    final name = (validatedArgs['contact_name'] as String? ?? '').trim();
    final phone = (validatedArgs['phone_number'] as String? ?? '').trim();
    final msg = (validatedArgs['message'] as String? ?? '').trim();
    final target = name.isNotEmpty ? name : phone;
    return ToolConfirmationPreview(
      title: 'WhatsApp ${target.isNotEmpty ? target : 'contact'}',
      subtitle: msg.isNotEmpty ? '"$msg"' : 'Open WhatsApp chat',
      summary: 'Open WhatsApp draft to ${target.isNotEmpty ? target : 'contact'}',
    );
  }

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final message = (invocation.args['message'] as String? ?? '').trim();
    final resolved = await _resolveContactTarget(
      context: context,
      rawContactName: invocation.args['contact_name'] as String?,
      rawDirectValue: invocation.args['phone_number'] as String?,
      needEmail: false,
    );
    if (resolved.errorResult != null) return resolved.errorResult!;

    final outcome = await context.permissionCoordinator.bridge.composeWhatsApp(
      phoneNumber: resolved.resolvedValue!,
      message: message,
    );
    if (!outcome.ok) {
      return ToolResult.error(
        errorCode: outcome.errorCode ?? 'WHATSAPP_FAILED',
        message: outcome.message,
      );
    }

    final displayName = resolved.resolvedName ?? resolved.resolvedValue!;
    return ToolResult.success(
      data: {
        'contact': displayName,
        'phone_number': resolved.resolvedValue,
        'message': message,
      },
      userMessage:
          'Opened WhatsApp to $displayName with your message drafted and ready to send.',
      uiCardTitle: 'WhatsApp ready',
      uiCardSubtitle: '$displayName · Tap Send in WhatsApp',
    );
  }
}

/// Opens the default SMS/Messages app pre-filled with recipient and message.
class SendSmsTool extends AgentTool {
  @override
  String get name => 'send_sms';

  @override
  String get displayName => 'SMS Message';

  @override
  String get category => 'communication';

  @override
  String get description =>
      'Drafts an SMS text message and opens the user\'s Messages app pre-filled with recipient and text ready to tap Send.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.localMutation;

  @override
  bool get requiresConfirmation => true;

  @override
  Map<String, ToolParamSpec> get parameters => const {
    'contact_name': ToolParamSpec(
      type: 'string',
      required: false,
      description: 'Name or nickname of the recipient.',
    ),
    'phone_number': ToolParamSpec(
      type: 'string',
      required: false,
      description: 'Recipient phone number if already known.',
    ),
    'message': ToolParamSpec(
      type: 'string',
      required: true,
      description: 'SMS text to pre-fill.',
    ),
  };

  @override
  ToolConfirmationPreview buildConfirmationPreview(
    Map<String, dynamic> validatedArgs,
  ) {
    final name = (validatedArgs['contact_name'] as String? ?? '').trim();
    final phone = (validatedArgs['phone_number'] as String? ?? '').trim();
    final msg = (validatedArgs['message'] as String? ?? '').trim();
    final target = name.isNotEmpty ? name : phone;
    return ToolConfirmationPreview(
      title: 'SMS ${target.isNotEmpty ? target : 'contact'}',
      subtitle: msg.isNotEmpty ? '"$msg"' : 'Open Messages draft',
      summary: 'Open SMS draft to ${target.isNotEmpty ? target : 'contact'}',
    );
  }

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final message = (invocation.args['message'] as String? ?? '').trim();
    final resolved = await _resolveContactTarget(
      context: context,
      rawContactName: invocation.args['contact_name'] as String?,
      rawDirectValue: invocation.args['phone_number'] as String?,
      needEmail: false,
    );
    if (resolved.errorResult != null) return resolved.errorResult!;

    final outcome = await context.permissionCoordinator.bridge.composeSms(
      phoneNumber: resolved.resolvedValue!,
      message: message,
    );
    if (!outcome.ok) {
      return ToolResult.error(
        errorCode: outcome.errorCode ?? 'SMS_FAILED',
        message: outcome.message,
      );
    }

    final displayName = resolved.resolvedName ?? resolved.resolvedValue!;
    return ToolResult.success(
      data: {
        'contact': displayName,
        'phone_number': resolved.resolvedValue,
        'message': message,
      },
      userMessage:
          'Opened Messages to $displayName with your SMS drafted and ready to send.',
      uiCardTitle: 'SMS draft ready',
      uiCardSubtitle: '$displayName · Tap Send in Messages',
    );
  }
}

/// Opens the user's Email app pre-filled with recipient, subject, and body.
class SendEmailTool extends AgentTool {
  @override
  String get name => 'send_email';

  @override
  String get displayName => 'Email Draft';

  @override
  String get category => 'communication';

  @override
  String get description =>
      'Drafts an email and opens the user\'s Email app pre-filled with recipient, subject, and body ready to review and tap Send.';

  @override
  ToolSafetyTier get safetyTier => ToolSafetyTier.localMutation;

  @override
  bool get requiresConfirmation => true;

  @override
  Map<String, ToolParamSpec> get parameters => const {
    'contact_name': ToolParamSpec(
      type: 'string',
      required: false,
      description: 'Name or nickname of the recipient to look up in contacts.',
    ),
    'to_email': ToolParamSpec(
      type: 'string',
      required: false,
      description: 'Direct recipient email address if already known.',
    ),
    'subject': ToolParamSpec(
      type: 'string',
      required: true,
      description: 'Email subject line.',
    ),
    'body': ToolParamSpec(
      type: 'string',
      required: true,
      description: 'Email body text.',
    ),
  };

  @override
  ToolConfirmationPreview buildConfirmationPreview(
    Map<String, dynamic> validatedArgs,
  ) {
    final name = (validatedArgs['contact_name'] as String? ?? '').trim();
    final email = (validatedArgs['to_email'] as String? ?? '').trim();
    final subject = (validatedArgs['subject'] as String? ?? '').trim();
    final target = name.isNotEmpty ? name : email;
    return ToolConfirmationPreview(
      title: 'Email ${target.isNotEmpty ? target : 'recipient'}',
      subtitle: subject.isNotEmpty ? 'Subject: $subject' : 'Open Email draft',
      summary: 'Open Email draft to ${target.isNotEmpty ? target : 'recipient'}',
    );
  }

  @override
  Future<ToolResult> execute(
    ToolInvocation invocation,
    AgentContext context,
  ) async {
    final subject = (invocation.args['subject'] as String? ?? '').trim();
    final body = (invocation.args['body'] as String? ?? '').trim();
    final resolved = await _resolveContactTarget(
      context: context,
      rawContactName: invocation.args['contact_name'] as String?,
      rawDirectValue: invocation.args['to_email'] as String?,
      needEmail: true,
    );
    if (resolved.errorResult != null) return resolved.errorResult!;

    final outcome = await context.permissionCoordinator.bridge.composeEmail(
      to: resolved.resolvedValue!,
      subject: subject,
      body: body,
    );
    if (!outcome.ok) {
      return ToolResult.error(
        errorCode: outcome.errorCode ?? 'EMAIL_FAILED',
        message: outcome.message,
      );
    }

    final displayName = resolved.resolvedName ?? resolved.resolvedValue!;
    return ToolResult.success(
      data: {
        'contact': displayName,
        'to': resolved.resolvedValue,
        'subject': subject,
      },
      userMessage:
          'Opened your Email app with the draft to $displayName ready to send.',
      uiCardTitle: 'Email draft ready',
      uiCardSubtitle: '$displayName · $subject',
    );
  }
}
