import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/settings_provider.dart';
import '../widgets/app_page.dart';
import '../widgets/settings_tile.dart';

class LanguageSelectionScreen extends ConsumerWidget {
  const LanguageSelectionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final language = ref.watch(languageProvider);
    final settings = ref.read(settingsProvider.notifier);

    return AppPage(
      title: 'Language',
      body: ListView(
        padding: AppPage.contentPadding,
        children: [
          SettingsTile(
            icon: Icons.language_rounded,
            title: 'English (US)',
            selected: language == 'English (US)',
            onTap: () {
              settings.updateLanguage('English (US)');
              context.pop();
            },
          ),
          const SizedBox(height: 8),
          SettingsTile(
            icon: Icons.translate_rounded,
            title: 'Urdu',
            selected: language == 'Urdu',
            onTap: () {
              settings.updateLanguage('Urdu');
              context.pop();
            },
          ),
        ],
      ),
    );
  }
}
