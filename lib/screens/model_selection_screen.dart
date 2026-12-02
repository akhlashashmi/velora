import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/live_model.dart';
import '../providers/settings_provider.dart';
import '../widgets/app_page.dart';
import '../widgets/settings_tile.dart';

class ModelSelectionScreen extends ConsumerWidget {
  const ModelSelectionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedModel = ref.watch(selectedModelProvider);
    final settings = ref.read(settingsProvider.notifier);

    return AppPage(
      title: 'Live model',
      body: ListView.separated(
        padding: AppPage.contentPadding,
        itemCount: LiveModelOption.all.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final model = LiveModelOption.all[index];
          return SettingsTile(
            icon: model.id == 'gemini-4-live'
                ? Icons.auto_awesome_rounded
                : Icons.bolt_rounded,
            title: model.badge == null
                ? model.name
                : '${model.name} (${model.badge})',
            subtitle: model.subtitle,
            selected: selectedModel.id == model.id,
            onTap: () => settings.updateModelId(model.id),
          );
        },
      ),
    );
  }
}
