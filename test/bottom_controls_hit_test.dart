import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:velora/models/session_state.dart';
import 'package:velora/providers/session_provider.dart';
import 'package:velora/screens/home_screen.dart';

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;

  testWidgets('Keyboard button can be tapped when active', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    container.read(sessionProvider.notifier).state = const SessionState(
      callState: LiveCallState.listening,
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: HomeScreen(),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byIcon(Icons.keyboard_rounded), findsOneWidget);

    // Tap keyboard button
    await tester.tap(find.byIcon(Icons.keyboard_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Verify text input sheet appeared
    expect(find.text('Type to Velo AI'), findsOneWidget);
  });

  testWidgets('End Call button can be tapped when active', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    container.read(sessionProvider.notifier).state = const SessionState(
      callState: LiveCallState.listening,
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: HomeScreen(),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byIcon(Icons.call_end_rounded), findsOneWidget);

    // Tap end call button
    await tester.tap(find.byIcon(Icons.call_end_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Verify state transitioned to disconnected
    expect(container.read(sessionProvider).callState, LiveCallState.disconnected);
  });
}
