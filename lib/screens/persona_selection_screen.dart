import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';

import 'package:velora/models/persona.dart';
import 'package:velora/models/voice_profile.dart';
import 'package:velora/providers/settings_provider.dart';
import 'package:velora/theme/app_colors.dart';

class PersonaSelectionScreen extends ConsumerWidget {
  const PersonaSelectionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final settings = ref.watch(settingsProvider);
    final selectedId = settings.selectedPersonaId;
    final customPersonas = settings.customPersonas;

    // Separate pure custom personas from preset overrides
    final presetIds = Persona.presets.map((p) => p.id).toSet();
    final pureCustomPersonas =
        customPersonas.where((p) => !presetIds.contains(p.id)).toList();

    return Scaffold(
      backgroundColor:
          isDark ? AppColors.darkBackground : AppColors.lightBackground,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back,
            color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
          ),
          onPressed: () => context.pop(),
        ),
        title: Text(
          'Choose Persona',
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.w600,
            color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primary,
        onPressed: () => context.push('/settings/personas/create'),
        icon: const Icon(Icons.add, color: Colors.white),
        label: Text(
          'Create Custom',
          style: GoogleFonts.inter(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
      ).animate().scale(delay: 200.ms, curve: Curves.easeOutBack),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8.0, left: 4.0),
            child: Text(
              'Presets (Editable)',
              style: GoogleFonts.poppins(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: isDark
                    ? AppColors.darkTextSecondary
                    : AppColors.lightTextSecondary,
              ),
            ),
          ),
          ...Persona.presets.map((preset) {
            // Check if this preset has custom user modifications
            final override = customPersonas
                .where((p) => p.id == preset.id)
                .firstOrNull;
            final effectivePersona = override ?? preset;
            final isCustomized = override != null;

            return Padding(
              padding: const EdgeInsets.only(bottom: 12.0),
              child: _PersonaCard(
                persona: effectivePersona,
                isSelected: selectedId == preset.id,
                isDark: isDark,
                isCustomized: isCustomized,
                onTap: () {
                  ref
                      .read(settingsProvider.notifier)
                      .updateSelectedPersonaId(preset.id);
                },
                onEdit: () {
                  context.push(
                    '/settings/personas/create',
                    extra: effectivePersona,
                  );
                },
              ),
            );
          }).toList().animate(interval: 50.ms).fadeIn().slideY(begin: 0.1),

          if (pureCustomPersonas.isNotEmpty) ...[
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.only(bottom: 8.0, left: 4.0),
              child: Text(
                'Custom Personas',
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.lightTextSecondary,
                ),
              ),
            ),
            ...pureCustomPersonas.map((persona) => Padding(
                  padding: const EdgeInsets.only(bottom: 12.0),
                  child: _PersonaCard(
                    persona: persona,
                    isSelected: selectedId == persona.id,
                    isDark: isDark,
                    onTap: () {
                      ref
                          .read(settingsProvider.notifier)
                          .updateSelectedPersonaId(persona.id);
                    },
                    onEdit: () {
                      context.push(
                        '/settings/personas/create',
                        extra: persona,
                      );
                    },
                    onDelete: () {
                      _confirmDelete(context, ref, persona);
                    },
                  ),
                )).toList().animate(interval: 50.ms).fadeIn().slideY(begin: 0.1),
          ],
          const SizedBox(height: 80),
        ],
      ),
    );
  }

  void _confirmDelete(BuildContext context, WidgetRef ref, Persona persona) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: Text('Delete ${persona.name}?'),
        content:
            const Text('Are you sure you want to delete this custom persona?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              ref
                  .read(settingsProvider.notifier)
                  .deleteCustomPersona(persona.id);
              Navigator.of(ctx).pop();
            },
            child:
                const Text('Delete', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
  }
}

class _PersonaCard extends StatelessWidget {
  final Persona persona;
  final bool isSelected;
  final bool isDark;
  final bool isCustomized;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback? onDelete;

  const _PersonaCard({
    required this.persona,
    required this.isSelected,
    required this.isDark,
    this.isCustomized = false,
    required this.onTap,
    required this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final voice = VoiceProfile.getById(persona.defaultVoiceId);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkCard : AppColors.lightCard,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected
                  ? AppColors.primary
                  : (isDark
                      ? AppColors.darkCardBorder
                      : AppColors.lightCardBorder),
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: AppColors.primaryGradient,
                ),
                child: Icon(persona.iconData, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            persona.name,
                            style: GoogleFonts.poppins(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? AppColors.darkTextPrimary
                                  : AppColors.lightTextPrimary,
                            ),
                          ),
                        ),
                        if (isCustomized) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF3B82F6).withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                  color: const Color(0xFF3B82F6), width: 0.8),
                            ),
                            child: Text(
                              'Edited',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF60A5FA),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      persona.description,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: isDark
                            ? AppColors.darkTextSecondary
                            : AppColors.lightTextSecondary,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Adopted voice chip
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF161A29)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF262C42)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.graphic_eq_rounded,
                            size: 13,
                            color: isDark
                                ? const Color(0xFFA78BFA)
                                : const Color(0xFF7C3AED),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Voice: ${voice.name} (${voice.gender.name})',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: isDark
                                  ? const Color(0xFFCBD5E1)
                                  : const Color(0xFF475569),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                children: [
                  Icon(
                    isSelected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: isSelected
                        ? AppColors.primary
                        : (isDark
                            ? AppColors.darkTextSecondary
                            : AppColors.lightTextSecondary),
                    size: 22,
                  ),
                  const SizedBox(height: 6),
                  IconButton(
                    icon: Icon(
                      Icons.edit_outlined,
                      size: 20,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                    tooltip: 'Edit persona & voice',
                    onPressed: onEdit,
                    constraints: const BoxConstraints(),
                    padding: const EdgeInsets.all(6),
                  ),
                  if (onDelete != null)
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 20,
                        color: Colors.redAccent,
                      ),
                      tooltip: 'Delete custom persona',
                      onPressed: onDelete,
                      constraints: const BoxConstraints(),
                      padding: const EdgeInsets.all(6),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

