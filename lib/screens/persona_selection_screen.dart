import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/persona.dart';
import '../models/voice_profile.dart';
import '../providers/settings_provider.dart';
import '../widgets/app_page.dart';
import '../widgets/app_action_button.dart';

class PersonaSelectionScreen extends ConsumerWidget {
  const PersonaSelectionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final presetIds = Persona.presets.map((persona) => persona.id).toSet();
    final custom = settings.customPersonas.where(
      (persona) => !presetIds.contains(persona.id),
    );

    Widget card(Persona persona, {bool canDelete = false}) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: _PersonaCard(
          persona: persona,
          isSelected: settings.selectedPersonaId == persona.id,
          onTap: () => notifier.updateSelectedPersonaId(persona.id),
          onEdit: () =>
              context.push('/settings/personas/create', extra: persona),
          onDelete: canDelete
              ? () => _confirmDelete(context, ref, persona)
              : null,
        ),
      );
    }

    return AppPage(
      title: 'Personas',
      footer: AppActionButton(
        onPressed: () => context.push('/settings/personas/create'),
        icon: Icons.add_rounded,
        label: 'New persona',
      ),
      body: ListView(
        padding: AppPage.contentPadding,
        children: [
          const PageSectionLabel('Presets'),
          for (final preset in Persona.presets)
            card(Persona.getById(preset.id, custom: settings.customPersonas)),
          if (custom.isNotEmpty) ...[
            const SizedBox(height: 14),
            const PageSectionLabel('Custom personas'),
            for (final persona in custom) card(persona, canDelete: true),
          ],
        ],
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Persona persona,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => PageConfirmationDialog(
        title: 'Delete ${persona.name}?',
        message:
            'This persona will be removed from your library. Saved chats can still use their saved version.',
        confirmLabel: 'Delete',
      ),
    );
    if (confirmed == true && context.mounted) {
      await ref.read(settingsProvider.notifier).deleteCustomPersona(persona.id);
    }
  }
}

class _PersonaCard extends StatelessWidget {
  const _PersonaCard({
    required this.persona,
    required this.isSelected,
    required this.onTap,
    required this.onEdit,
    this.onDelete,
  });

  final Persona persona;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final voice = VoiceProfile.getById(persona.defaultVoiceId);

    return PagePanel(
      selected: isSelected,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PageIcon(persona.iconData, selected: isSelected),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(persona.name, style: colors.label),
                if (persona.description.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    persona.description,
                    style: colors.supporting,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 5),
                Text('Voice · ${voice.name}', style: colors.caption),
              ],
            ),
          ),
          if (isSelected) ...[
            const SizedBox(width: 4),
            Icon(Icons.check_rounded, size: 18, color: colors.accent),
          ],
          const SizedBox(width: 4),
          if (onDelete == null)
            IconButton(
              tooltip: 'Edit persona',
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined, size: 19),
              color: colors.muted,
            )
          else
            PopupMenuButton<String>(
              tooltip: 'Persona actions',
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (value) => value == 'edit' ? onEdit() : onDelete!(),
              itemBuilder: (context) => [
                const PopupMenuItem(value: 'edit', child: Text('Edit persona')),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(
                    'Delete persona',
                    style: TextStyle(color: colors.danger),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
