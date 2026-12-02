import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velora/models/voice_profile.dart';
import 'package:velora/models/session_state.dart';
import 'package:velora/providers/session_provider.dart';
import 'package:velora/providers/settings_provider.dart';
import 'package:velora/screens/voice_selection_screen.dart';
import 'package:velora/services/audio_service.dart';
import 'package:velora/services/voice_preview_service.dart';

void main() {
  testWidgets(
    'preview controls play and stop without changing the chosen voice',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final audio = AudioService();
      final preview = _TestPreview(audio);
      final container = ProviderContainer(
        overrides: [
          audioServiceProvider.overrideWithValue(audio),
          voicePreviewServiceProvider.overrideWithValue(preview),
          apiKeyProvider.overrideWithValue('test-key'),
          selectedVoiceIdProvider.overrideWithValue('puck'),
        ],
      );
      addTearDown(audio.dispose);
      addTearDown(preview.dispose);
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: VoiceSelectionScreen()),
        ),
      );
      await tester.pump();

      expect(find.text('All'), findsOneWidget);
    expect(find.textContaining('Tap play to listen'), findsNothing);
      await tester.tap(find.byTooltip('Preview Charon'));
      await tester.pump();
      expect(preview.voiceId, 'charon');
      expect(container.read(selectedVoiceIdProvider), 'puck');
      expect(find.byTooltip('Stop Charon preview'), findsOneWidget);

      await tester.tap(find.byTooltip('Stop Charon preview'));
      await tester.pump();
      expect(preview.voiceId, isNull);

      container.read(sessionProvider.notifier).state = const SessionState(
        callState: LiveCallState.listening,
      );
      await tester.pump();
      expect(
        find.text('End your call to hear voice previews.'),
        findsOneWidget,
      );
      final button = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.play_arrow_rounded).first,
      );
      expect(button.onPressed, isNull);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'top gender tab bar hides when scrolling up and returns on scroll down',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final audio = AudioService();
      final preview = _TestPreview(audio);
      final container = ProviderContainer(
        overrides: [
          audioServiceProvider.overrideWithValue(audio),
          voicePreviewServiceProvider.overrideWithValue(preview),
          apiKeyProvider.overrideWithValue('test-key'),
          selectedVoiceIdProvider.overrideWithValue('puck'),
        ],
      );
      addTearDown(audio.dispose);
      addTearDown(preview.dispose);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: VoiceSelectionScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final tabBarFinder = find.byType(SegmentedButton<VoiceGender?>);
      expect(tabBarFinder, findsOneWidget);
      final initialTop = tester.getTopLeft(tabBarFinder).dy;

      // Scroll up (drag finger upward) to scroll down the voice list.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -260));
      await tester.pumpAndSettle();

      // The floating tab bar collapses out of view while scrolled down.
      expect(tabBarFinder, findsNothing);

      // Scroll back down slightly to reveal the floating tab bar.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 120));
      await tester.pumpAndSettle();

      expect(tabBarFinder, findsOneWidget);
      expect(tester.getTopLeft(tabBarFinder).dy, closeTo(initialTop, 1.0));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

class _TestPreview extends VoicePreviewService {
  _TestPreview(super.audio);

  String? _current;

  @override
  String? get voiceId => _current;

  @override
  Future<void> play({
    required VoiceProfile voice,
    required String apiKey,
    required String language,
    String? modelId,
  }) async {
    _current = voice.id;
    notifyListeners();
  }

  @override
  Future<void> stop() async {
    _current = null;
    notifyListeners();
  }
}
