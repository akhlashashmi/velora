import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:velora/models/persona.dart';
import 'package:velora/models/voice_profile.dart';
import 'package:velora/providers/settings_provider.dart';
import 'package:velora/theme/app_colors.dart';

class CreatePersonaScreen extends ConsumerStatefulWidget {
  final Persona? personaToEdit;

  const CreatePersonaScreen({super.key, this.personaToEdit});

  @override
  ConsumerState<CreatePersonaScreen> createState() => _CreatePersonaScreenState();
}

class _CreatePersonaScreenState extends ConsumerState<CreatePersonaScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  late final TextEditingController _promptController;
  late String _selectedVoiceId;
  late final bool _isEditing;
  late final bool _isPreset;

  @override
  void initState() {
    super.initState();
    final toEdit = widget.personaToEdit;
    _isEditing = toEdit != null;
    _isPreset = _isEditing && Persona.presets.any((p) => p.id == toEdit!.id);

    _nameController = TextEditingController(text: toEdit?.name ?? '');
    _descController = TextEditingController(text: toEdit?.description ?? '');
    _promptController = TextEditingController(text: toEdit?.systemPrompt ?? '');
    _selectedVoiceId = toEdit?.defaultVoiceId ?? 'puck';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    _promptController.dispose();
    super.dispose();
  }

  void _save() {
    if (_formKey.currentState?.validate() ?? false) {
      final id = widget.personaToEdit?.id ??
          'custom_${DateTime.now().millisecondsSinceEpoch}';
      final icon = widget.personaToEdit?.iconName ?? 'person';

      final updatedPersona = Persona(
        id: id,
        name: _nameController.text.trim(),
        description: _descController.text.trim(),
        systemPrompt: _promptController.text.trim(),
        iconName: icon,
        defaultVoiceId: _selectedVoiceId,
      );

      ref.read(settingsProvider.notifier).saveOrUpdatePersona(updatedPersona);

      final voiceName = VoiceProfile.getById(_selectedVoiceId).name;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Persona "${updatedPersona.name}" saved with adopted voice $voiceName.',
          ),
          backgroundColor: AppColors.primary,
          duration: const Duration(seconds: 2),
        ),
      );

      context.pop();
    }
  }

  void _confirmReset() {
    if (!_isPreset || widget.personaToEdit == null) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: Text('Reset ${widget.personaToEdit!.name}?'),
        content: const Text(
          'This will restore the original built-in system prompt and default voice for this preset.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              ref
                  .read(settingsProvider.notifier)
                  .resetPresetToDefault(widget.personaToEdit!.id);
              Navigator.of(ctx).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'Reset "${widget.personaToEdit!.name}" to default preset.',
                  ),
                  backgroundColor: const Color(0xFF10B981),
                  duration: const Duration(seconds: 2),
                ),
              );
              context.pop();
            },
            child: const Text(
              'Reset to Default',
              style: TextStyle(color: Color(0xFFEF4444)),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final allVoices = [...VoiceProfile.femaleVoices, ...VoiceProfile.maleVoices];

    return Scaffold(
      backgroundColor:
          isDark ? AppColors.darkBackground : AppColors.lightBackground,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back,
            color: isDark
                ? AppColors.darkTextPrimary
                : AppColors.lightTextPrimary,
          ),
          onPressed: () => context.pop(),
        ),
        title: Text(
          _isEditing ? 'Edit Persona' : 'Create Persona',
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.w600,
            color:
                isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
          ),
        ),
        actions: [
          if (_isPreset)
            IconButton(
              icon: const Icon(Icons.restart_alt_rounded, color: Color(0xFFF59E0B)),
              tooltip: 'Reset to preset default',
              onPressed: _confirmReset,
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
          children: [
            if (_isPreset) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF334155)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline_rounded,
                        color: Color(0xFF60A5FA), size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Editing a preset persona. Saving overrides the default behavior with your custom instructions and voice.',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: const Color(0xFFCBD5E1),
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ] else ...[
              Text(
                'Design your assistant. Give them a role, conversational guidelines, and choose their adopted voice.',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  color: isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.lightTextSecondary,
                ),
              ),
              const SizedBox(height: 20),
            ],

            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Persona Name',
                hintText: 'e.g. Travel Guide, Coding Mentor, Interviewer',
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Name is required'
                  : null,
            ),
            const SizedBox(height: 16),

            TextFormField(
              controller: _descController,
              decoration: const InputDecoration(
                labelText: 'Short Description',
                hintText: 'e.g. Sharp mock interviewer for technical prep.',
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Description is required'
                  : null,
            ),
            const SizedBox(height: 20),

            // Adopted Voice Selector
            Text(
              'Adopted Voice',
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: isDark
                    ? AppColors.darkTextSecondary
                    : AppColors.lightTextSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkCard : AppColors.lightCard,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isDark
                      ? AppColors.darkCardBorder
                      : AppColors.lightCardBorder,
                ),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: _selectedVoiceId,
                  isExpanded: true,
                  dropdownColor:
                      isDark ? const Color(0xFF131726) : Colors.white,
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                  items: allVoices.map((voice) {
                    final isFemale = voice.gender == VoiceGender.female;
                    return DropdownMenuItem<String>(
                      value: voice.id,
                      child: Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isFemale
                                  ? const Color(0xFFF472B6)
                                  : const Color(0xFF60A5FA),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            voice.name,
                            style: GoogleFonts.inter(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: isDark ? Colors.white : Colors.black87,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '(${voice.descriptor} • ${voice.gender.name})',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() => _selectedVoiceId = val);
                    }
                  },
                ),
              ),
            ),
            const SizedBox(height: 20),

            TextFormField(
              controller: _promptController,
              maxLines: 9,
              decoration: const InputDecoration(
                labelText: 'System Instruction / Prompt',
                hintText:
                    'Specify tone, perspective, behavioral boundaries, and core knowledge domain.',
                alignLabelWithHint: true,
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'System instruction is required'
                  : null,
            ),
            const SizedBox(height: 32),

            ElevatedButton(
              onPressed: _save,
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(double.infinity, 54),
                backgroundColor: AppColors.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: Text(
                _isEditing ? 'Save Changes' : 'Save Persona',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),

            if (_isPreset) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _confirmReset,
                icon: const Icon(Icons.restart_alt_rounded,
                    size: 18, color: Color(0xFFEF4444)),
                label: Text(
                  'Reset to Preset Default',
                  style: GoogleFonts.inter(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFFEF4444),
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                  side: const BorderSide(color: Color(0xFF5B1E28)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }
}
