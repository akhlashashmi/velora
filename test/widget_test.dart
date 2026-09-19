import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:velora/app.dart';

void main() {
  testWidgets('VeloApp smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: VeloApp()));
    expect(find.byType(VeloApp), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 500));
  });
}
