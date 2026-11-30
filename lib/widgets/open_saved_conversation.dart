import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/session_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/history_provider.dart';
import '../models/persona.dart';
import '../services/error_service.dart';
import 'app_page.dart';
import 'app_snackbar.dart';

final openingSavedConversationProvider =
    NotifierProvider<SavedConversationOpening, int?>(
      SavedConversationOpening.new,
    );

class SavedConversationOpening extends Notifier<int?> {
  @override
  int? build() => null;

  bool begin(int id) {
    if (state != null) return false;
    state = id;
    return true;
  }

  void finish() => state = null;
}

Future<void> openSavedConversation(
  BuildContext context,
  WidgetRef ref,
  int conversationId,
) async {
  final opening = ref.read(openingSavedConversationProvider.notifier);
  if (!opening.begin(conversationId)) return;
  try {
    final session = ref.read(sessionProvider.notifier);
    bool opened;
    try {
      opened = await session.openConversation(conversationId);
    } on MissingConversationPersona catch (missing) {
      if (!context.mounted) return;
      final custom = ref.read(settingsProvider).customPersonas;
      final personas = {
        for (final persona in [...Persona.presets, ...custom])
          persona.id: persona,
      }.values.toList();
      final replacement = await showDialog<String>(
        context: context,
        builder: (context) => _MissingPersonaDialog(
          name: missing.personaName,
          personas: personas,
        ),
      );
      if (replacement == null || !context.mounted) return;
      opened = await session.openConversation(
        conversationId,
        replacementPersonaId: replacement,
      );
    }
    if (opened && context.mounted) {
      final notice = ref.read(sessionProvider).notice;
      Scaffold.maybeOf(context)?.closeDrawer();
      context.go('/home');
      if (notice != null) AppSnackbar.showInfo(context, notice);
    } else if (context.mounted) {
      AppSnackbar.showInfo(
        context,
        'Please wait for the current call to finish connecting, then try again.',
      );
    }
  } on ConversationUnavailable {
    if (context.mounted) {
      ref.invalidate(conversationHistoryProvider(''));
      AppSnackbar.showInfo(
        context,
        'This conversation has been deleted and is no longer available.',
      );
    }
  } on MissingConversationPersona {
    if (context.mounted) {
      AppSnackbar.showInfo(
        context,
        'That persona is no longer available. Open the chat again to choose another.',
      );
    }
  } catch (error) {
    if (context.mounted) {
      ErrorService.handleError(error, source: 'History', context: context);
    }
  } finally {
    opening.finish();
  }
}

class _MissingPersonaDialog extends StatelessWidget {
  const _MissingPersonaDialog({required this.name, required this.personas});

  final String name;
  final List<Persona> personas;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return AlertDialog(
      backgroundColor: colors.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.border),
      ),
      title: Text('Choose a persona to continue', style: colors.heading),
      content: SizedBox(
        width: 360,
        child: CustomScrollView(
          shrinkWrap: true,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  '“$name” is no longer available, and this older chat has no saved persona version. Your messages are safe. Choose who to continue with.',
                  style: colors.body,
                ),
              ),
            ),
            SliverList.builder(
              itemCount: personas.length,
              itemBuilder: (context, index) {
                final persona = personas[index];
                return ListTile(
                  leading: Icon(persona.iconData, color: colors.accent),
                  title: Text(persona.name, style: colors.label),
                  onTap: () => Navigator.of(context).pop(persona.id),
                );
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
