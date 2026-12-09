import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'screens/splash_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/home_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/api_key_screen.dart';
import 'screens/voice_selection_screen.dart';
import 'screens/theme_screen.dart';
import 'screens/language_selection_screen.dart';
import 'screens/model_selection_screen.dart';
import 'screens/persona_selection_screen.dart';
import 'screens/create_persona_screen.dart';
import 'screens/logs_screen.dart';
import 'screens/digital_assistant_screen.dart';
import 'screens/agent_tools_screen.dart';
import 'screens/conversation_history_screen.dart';
import 'screens/conversation_detail_screen.dart';
import 'screens/reminders_screen.dart';
import 'models/persona.dart';

final goRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const SplashScreen(),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(opacity: animation, child: child);
          },
        ),
      ),
      GoRoute(
        path: '/onboarding',
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const OnboardingScreen(),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(opacity: animation, child: child);
          },
        ),
      ),
      GoRoute(
        path: '/home',
        builder: (context, state) => const HomeScreen(),
      ),
      GoRoute(
        path: '/reminders',
        builder: (context, state) => const RemindersScreen(),
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const SettingsScreen(),
        routes: [
          GoRoute(
            path: 'api-key',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const ApiKeyScreen(),
              transitionsBuilder: (context, animation, secondaryAnimation, child) {
                return SlideTransition(
                  position: animation.drive(Tween(
                    begin: const Offset(1, 0),
                    end: Offset.zero,
                  ).chain(CurveTween(curve: Curves.ease))),
                  child: child,
                );
              },
            ),
          ),
          GoRoute(
            path: 'language',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const LanguageSelectionScreen(),
              transitionsBuilder: (context, animation, secondaryAnimation, child) {
                return SlideTransition(
                  position: animation.drive(Tween(
                    begin: const Offset(1, 0),
                    end: Offset.zero,
                  ).chain(CurveTween(curve: Curves.ease))),
                  child: child,
                );
              },
            ),
          ),
          GoRoute(
            path: 'personas',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const PersonaSelectionScreen(),
              transitionsBuilder: (context, animation, secondaryAnimation, child) {
                return SlideTransition(
                  position: animation.drive(Tween(
                    begin: const Offset(1, 0),
                    end: Offset.zero,
                  ).chain(CurveTween(curve: Curves.ease))),
                  child: child,
                );
              },
            ),
            routes: [
              GoRoute(
                path: 'create',
                pageBuilder: (context, state) => CustomTransitionPage(
                  key: state.pageKey,
                  child: CreatePersonaScreen(
                    personaToEdit: state.extra is Persona ? state.extra as Persona : null,
                  ),
                  transitionsBuilder: (context, animation, secondaryAnimation, child) {
                    return SlideTransition(
                      position: animation.drive(Tween(
                        begin: const Offset(0, 1),
                        end: Offset.zero,
                      ).chain(CurveTween(curve: Curves.ease))),
                      child: child,
                    );
                  },
                ),
              ),
            ]
          ),
          GoRoute(
            path: 'voice',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const VoiceSelectionScreen(),
              transitionsBuilder: (context, animation, secondaryAnimation, child) {
                return SlideTransition(
                  position: animation.drive(Tween(
                    begin: const Offset(1, 0),
                    end: Offset.zero,
                  ).chain(CurveTween(curve: Curves.ease))),
                  child: child,
                );
              },
            ),
          ),
          GoRoute(
            path: 'model',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const ModelSelectionScreen(),
              transitionsBuilder: (context, animation, secondaryAnimation, child) {
                return SlideTransition(
                  position: animation.drive(Tween(
                    begin: const Offset(1, 0),
                    end: Offset.zero,
                  ).chain(CurveTween(curve: Curves.ease))),
                  child: child,
                );
              },
            ),
          ),
          GoRoute(
            path: 'theme',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const ThemeScreen(),
              transitionsBuilder: (context, animation, secondaryAnimation, child) {
                return SlideTransition(
                  position: animation.drive(Tween(
                    begin: const Offset(1, 0),
                    end: Offset.zero,
                  ).chain(CurveTween(curve: Curves.ease))),
                  child: child,
                );
              },
            ),
          ),
          GoRoute(
            path: 'logs',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const LogsScreen(),
              transitionsBuilder: (context, animation, secondaryAnimation, child) {
                return SlideTransition(
                  position: animation.drive(Tween(
                    begin: const Offset(1, 0),
                    end: Offset.zero,
                  ).chain(CurveTween(curve: Curves.ease))),
                  child: child,
                );
              },
            ),
          ),
          GoRoute(
            path: 'assistant',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const DigitalAssistantScreen(),
              transitionsBuilder: (context, animation, secondaryAnimation, child) {
                return SlideTransition(
                  position: animation.drive(Tween(
                    begin: const Offset(1, 0),
                    end: Offset.zero,
                  ).chain(CurveTween(curve: Curves.ease))),
                  child: child,
                );
              },
            ),
          ),
          GoRoute(
            path: 'tools',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const AgentToolsScreen(),
              transitionsBuilder: (context, animation, secondaryAnimation, child) {
                return SlideTransition(
                  position: animation.drive(Tween(
                    begin: const Offset(1, 0),
                    end: Offset.zero,
                  ).chain(CurveTween(curve: Curves.ease))),
                  child: child,
                );
              },
            ),
          ),
          GoRoute(
            path: 'history',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const ConversationHistoryScreen(),
              transitionsBuilder: (context, animation, secondaryAnimation, child) {
                return SlideTransition(
                  position: animation.drive(Tween(
                    begin: const Offset(1, 0),
                    end: Offset.zero,
                  ).chain(CurveTween(curve: Curves.ease))),
                  child: child,
                );
              },
            ),
            routes: [
              GoRoute(
                path: ':id',
                pageBuilder: (context, state) => CustomTransitionPage(
                  key: state.pageKey,
                  child: ConversationDetailScreen(
                    conversationId:
                        int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
                  ),
                  transitionsBuilder: (context, animation, secondaryAnimation, child) {
                    return SlideTransition(
                      position: animation.drive(Tween(
                        begin: const Offset(1, 0),
                        end: Offset.zero,
                      ).chain(CurveTween(curve: Curves.ease))),
                      child: child,
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});
