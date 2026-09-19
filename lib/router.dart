import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:velora/screens/splash_screen.dart';
import 'package:velora/screens/home_screen.dart';
import 'package:velora/screens/settings_screen.dart';
import 'package:velora/screens/api_key_screen.dart';
import 'package:velora/screens/voice_selection_screen.dart';
import 'package:velora/screens/theme_screen.dart';
import 'package:velora/screens/language_selection_screen.dart';
import 'package:velora/screens/persona_selection_screen.dart';
import 'package:velora/screens/create_persona_screen.dart';
import 'package:velora/screens/logs_screen.dart';
import 'package:velora/models/persona.dart';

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
        path: '/home',
        builder: (context, state) => const HomeScreen(),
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
        ],
      ),
    ],
  );
});
