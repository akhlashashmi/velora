import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'agent/agent_providers.dart';
import 'app.dart';
import 'providers/session_provider.dart';
import 'providers/settings_provider.dart';
import 'router.dart';
import 'services/assistant_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  debugPrint('[VeloraMain] WidgetsFlutterBinding initialized');

  final container = ProviderContainer();
  container.read(settingsProvider);
  container.read(sessionProvider);
  // Eagerly attach native reminder channel and reconcile any alarms that fired
  // while Velora was closed.
  unawaited(container.read(reminderRepositoryProvider).reconcileWithNativeStorage());

  AssistantService.setIncomingHandler((call) async {
    final args = call.arguments as Map<dynamic, dynamic>?;
    switch (call.method) {
      case 'invokeAssistant':
        final invocationId = args?['invocationId'] as String?;
        if (invocationId != null && invocationId.isNotEmpty) {
          unawaited(
            container
                .read(sessionProvider.notifier)
                .startFreshAssistantChat(invocationId),
          );
        }
      case 'toggleMute':
        container
            .read(sessionProvider.notifier)
            .toggleMuteFromAssistant(args?['invocationId'] as String?);
      case 'endAssistantSession':
        await container
            .read(sessionProvider.notifier)
            .endAssistantSession(args?['invocationId'] as String?);
      case 'confirmToolAction':
        final confId = args?['confirmationId'] as String?;
        if (confId != null && confId.isNotEmpty) {
          unawaited(
            container
                .read(sessionProvider.notifier)
                .confirmPendingAction(confId),
          );
        }
      case 'cancelToolAction':
        final confId = args?['confirmationId'] as String?;
        if (confId != null && confId.isNotEmpty) {
          unawaited(
            container
                .read(sessionProvider.notifier)
                .cancelPendingAction(confId),
          );
        }
      case 'assistantRoleChanged':
        final isDefault = args?['isDefault'] as bool? ?? true;
        await container
            .read(sessionProvider.notifier)
            .handleAssistantRoleChanged(isDefault);
      case 'openMainApp':
        final route = args?['route'] as String? ?? '/home';
        final router = container.read(goRouterProvider);
        if (router.routeInformationProvider.value.uri.path != route) {
          router.go(route);
        }
    }
  });

  debugPrint('[VeloraMain] Signaling Flutter ready');
  unawaited(AssistantService.signalFlutterReady());

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.black,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  unawaited(
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]).catchError((_) {}),
  );

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const VeloraApp(),
    ),
  );
}
