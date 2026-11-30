import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velora/providers/settings_provider.dart';
import 'package:velora/screens/digital_assistant_screen.dart';
import 'package:velora/services/assistant_service.dart';

void main() {
  testWidgets('shows unsupported message when platform is not Android', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: DigitalAssistantScreen(
            statusLoader: () async => const AssistantStatus.unsupported(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Android only'), findsOneWidget);
  });

  testWidgets('shows system checks and readiness on Android', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiKeyProvider.overrideWithValue('test-key')],
        child: MaterialApp(
          home: DigitalAssistantScreen(
            statusLoader: () async => const AssistantStatus(
              supported: true,
              isDefaultAssistant: true,
              microphoneGranted: true,
              notificationsEnabled: true,
              roleSupported: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ready as your assistant'), findsOneWidget);
    expect(find.text('Default digital assistant'), findsOneWidget);
    expect(find.text('Microphone access'), findsOneWidget);
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Gemini API key'), findsOneWidget);
    expect(find.text('Default'), findsOneWidget);
    expect(find.text('Allowed'), findsOneWidget);
    expect(find.text('Enabled'), findsOneWidget);
    expect(find.text('Ready'), findsOneWidget);
  });
}
