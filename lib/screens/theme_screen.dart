import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/settings_provider.dart';
import '../widgets/app_page.dart';
import '../widgets/settings_tile.dart';

class ThemeScreen extends ConsumerWidget {
  const ThemeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeModeProvider);
    final settings = ref.read(settingsProvider.notifier);

    return AppPage(
      title: 'Appearance',
      body: ListView(
        padding: AppPage.contentPadding,
        children: [
          SettingsTile(
            icon: Icons.dark_mode_outlined,
            title: 'Dark',
            selected: theme == ThemeMode.dark,
            onTap: () {
              settings.updateThemeMode(ThemeMode.dark);
            },
          ),
          const SizedBox(height: 8),
          SettingsTile(
            icon: Icons.light_mode_outlined,
            title: 'Light',
            selected: theme == ThemeMode.light,
            onTap: () {
              settings.updateThemeMode(ThemeMode.light);
            },
          ),
          const SizedBox(height: 8),
          SettingsTile(
            icon: Icons.brightness_auto_outlined,
            title: 'System',
            selected: theme == ThemeMode.system,
            onTap: () {
              settings.updateThemeMode(ThemeMode.system);
            },
          ),
        ],
      ),
    );
  }
}
