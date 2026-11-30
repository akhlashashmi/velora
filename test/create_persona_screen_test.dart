import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velora/models/persona.dart';
import 'package:velora/screens/create_persona_screen.dart';

void main() {
  testWidgets(
    'edit persona top mode bar hides when scrolling up and returns on scroll down',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(320, 440);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: CreatePersonaScreen(personaToEdit: Persona.presets.first),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final modeBarFinder = find.byType(SegmentedButton<bool>);
      expect(modeBarFinder, findsOneWidget);

      await tester.tap(find.text('Manual'));
      await tester.pumpAndSettle();

      final initialTop = tester.getTopLeft(modeBarFinder).dy;

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -260));
      await tester.pumpAndSettle();
      expect(modeBarFinder, findsNothing);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, 120));
      await tester.pumpAndSettle();
      expect(modeBarFinder, findsOneWidget);
      expect(tester.getTopLeft(modeBarFinder).dy, closeTo(initialTop, 1.0));
    },
  );
}
