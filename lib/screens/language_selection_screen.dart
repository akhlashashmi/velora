import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/settings_provider.dart';
import '../widgets/app_page.dart';
import '../widgets/settings_tile.dart';

class LanguageSelectionScreen extends ConsumerWidget {
  const LanguageSelectionScreen({super.key});

  static const List<String> _popularLanguages = [
    'English (US)',
    'Urdu',
    'Spanish',
    'French',
    'Arabic',
    'Hindi',
    'Mandarin Chinese',
    'German',
    'Portuguese',
    'Japanese',
    'Korean',
    'Turkish',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentLanguage = ref.watch(languageProvider);
    final settings = ref.read(settingsProvider.notifier);

    return AppPage(
      title: 'Language',
      body: ListView.separated(
        padding: AppPage.contentPadding,
        itemCount: _popularLanguages.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final lang = _popularLanguages[index];
          return SettingsTile(
            icon: index == 0
                ? Icons.language_rounded
                : Icons.translate_rounded,
            title: lang,
            selected: currentLanguage == lang,
            onTap: () {
              settings.updateLanguage(lang);
              context.pop();
            },
          );
        },
      ),
    );
  }
}
