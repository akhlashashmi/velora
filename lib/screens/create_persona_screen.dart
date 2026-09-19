import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/persona.dart';
import '../models/voice_profile.dart';
import '../providers/settings_provider.dart';
import '../services/error_service.dart';
import '../services/persona_generator_service.dart';
import '../theme/app_colors.dart';
import '../widgets/app_snackbar.dart';

class CreatePersonaScreen extends ConsumerStatefulWidget {
  final Persona? personaToEdit;

  const CreatePersonaScreen({super.key, this.personaToEdit});

  @override
  ConsumerState<CreatePersonaScreen> createState() => _CreatePersonaScreenState();
}

class _CreatePersonaScreenState extends ConsumerState<CreatePersonaScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _behaviorController;
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  late final TextEditingController _promptController;

  late String _selectedVoiceId;
  late String _selectedIconName;
  late final bool _isEditing;
  late final bool _isPreset;

  bool _isGenerating = false;
  bool _hasGeneratedOrLoaded = false;
  bool _isManualMode = false;

  @override
  void initState() {
    super.initState();
    final toEdit = widget.personaToEdit;
    _isEditing = toEdit != null;
    _isPreset = _isEditing && Persona.presets.any((p) => p.id == toEdit!.id);

    _behaviorController = TextEditingController(text: toEdit?.description ?? '');
    _nameController = TextEditingController(text: toEdit?.name ?? '');
    _descController = TextEditingController(text: toEdit?.description ?? '');
    _promptController = TextEditingController(text: toEdit?.systemPrompt ?? '');
    _selectedVoiceId = toEdit?.defaultVoiceId ?? 'puck';
    _selectedIconName = toEdit?.iconName ?? 'chat';

    _hasGeneratedOrLoaded = _isEditing;
  }

  @override
  void dispose() {
    _behaviorController.dispose();
    _nameController.dispose();
    _descController.dispose();
    _promptController.dispose();
    super.dispose();
  }

  Future<void> _craftWithAi() async {
    final apiKey = ref.read(apiKeyProvider);
    if (apiKey == null || apiKey.trim().isEmpty) {
      HapticFeedback.lightImpact();
      AppSnackbar.showError(
        context,
        'API key required to create assistant personas.',
        actionLabel: 'Enter Key',
        onAction: () => context.push('/settings/api-key'),
      );
      return;
    }

    final input = _behaviorController.text.trim();
    if (input.isEmpty &&
        _nameController.text.trim().isEmpty &&
        _promptController.text.trim().isEmpty) {
      HapticFeedback.lightImpact();
      AppSnackbar.showInfo(
        context,
        'Please describe how you would like your assistant to behave.',
      );
      return;
    }

    final promptInput = input.isNotEmpty
        ? input
        : 'Name: ${_nameController.text}. Notes: ${_promptController.text}';

    setState(() => _isGenerating = true);
    HapticFeedback.selectionClick();

    try {
      final result = await PersonaGeneratorService.craftPersona(
        apiKey: apiKey,
        userInput: promptInput,
        existingDraftName: _nameController.text,
        existingDraftPrompt: _promptController.text,
      );

      if (!mounted) return;

      setState(() {
        _behaviorController.text = result.description;
        _nameController.text = result.name;
        _descController.text = result.description;
        _promptController.text = result.systemPrompt;
        _selectedVoiceId = result.recommendedVoiceId;
        _selectedIconName = result.iconName;
        _hasGeneratedOrLoaded = true;
      });

      HapticFeedback.mediumImpact();
      final voice = VoiceProfile.getById(result.recommendedVoiceId);
      if (mounted) {
        AppSnackbar.showSuccess(
          context,
          'Persona crafted with voice ${voice.name} (${voice.descriptor}).',
        );
      }
    } catch (e) {
      if (!mounted) return;
      ErrorService.handleError(e, source: 'Persona Creator', context: context);
    } finally {
      if (mounted) {
        setState(() => _isGenerating = false);
      }
    }
  }

  Future<void> _save() async {
    if (!_isManualMode && !_hasGeneratedOrLoaded && _nameController.text.trim().isEmpty) {
      if (_behaviorController.text.trim().isNotEmpty) {
        await _craftWithAi();
        if (!_hasGeneratedOrLoaded) return;
      } else {
        AppSnackbar.showInfo(
          context,
          'Please describe how you would like your assistant to behave.',
        );
        return;
      }
    }

    if (_formKey.currentState?.validate() ?? false) {
      final id = widget.personaToEdit?.id ??
          'custom_${DateTime.now().millisecondsSinceEpoch}';
      final icon = _selectedIconName;

      final updatedPersona = Persona(
        id: id,
        name: _nameController.text.trim().isNotEmpty
            ? _nameController.text.trim()
            : 'Custom Assistant',
        description: _descController.text.trim(),
        systemPrompt: _promptController.text.trim(),
        iconName: icon,
        defaultVoiceId: _selectedVoiceId,
      );

      ref.read(settingsProvider.notifier).saveOrUpdatePersona(updatedPersona);

      if (!mounted) return;

      final voiceName = VoiceProfile.getById(_selectedVoiceId).name;
      AppSnackbar.showSuccess(
        context,
        'Persona "${updatedPersona.name}" saved with voice $voiceName.',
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
          'This will restore the original prompt and voice for this preset.',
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
              AppSnackbar.showSuccess(
                context,
                'Reset "${widget.personaToEdit!.name}" to default preset.',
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
          _isEditing ? 'Edit Persona' : 'New Persona',
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.w600,
            fontSize: 18,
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
          padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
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
                        'Editing preset persona. Saving overrides default behavior with your custom configuration.',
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
              const SizedBox(height: 20),
            ],

            // Either AI Mode or Manual Mode — replacing each other cleanly
            if (!_isManualMode)
              _buildAiMode(context, isDark)
            else
              _buildManualMode(context, allVoices, isDark),

            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // AI MODE: Single question, single input, primary button, switch link
  // ---------------------------------------------------------------------------
  Widget _buildAiMode(BuildContext context, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Expressive Question
        Text(
          'How would you like your AI assistant to behave?',
          style: GoogleFonts.poppins(
            fontSize: 22,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.4,
            height: 1.3,
            color: isDark ? Colors.white : AppColors.lightTextPrimary,
          ),
        ),
        const SizedBox(height: 20),

        // Direct Text Input (No nested wrapper box)
        TextField(
          controller: _behaviorController,
          enabled: !_isGenerating,
          minLines: 5,
          maxLines: 9,
          style: GoogleFonts.inter(
            fontSize: 15,
            height: 1.45,
            color: isDark ? Colors.white : Colors.black87,
          ),
          decoration: InputDecoration(
            filled: true,
            fillColor: isDark ? const Color(0xFF101422) : const Color(0xFFF8FAFC),
            contentPadding: const EdgeInsets.all(18),
            hintText: _isEditing
                ? 'Describe changes to their personality, tone, or role...'
                : "Describe their personality, tone, or role in your own words...\n\nAI will craft the persona and adopt the perfect matching voice.",
            hintStyle: GoogleFonts.inter(
              fontSize: 14,
              color: isDark ? const Color(0xFF64748B) : Colors.black38,
              height: 1.45,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(
                color: isDark ? const Color(0xFF1E2638) : const Color(0xFFCBD5E1),
                width: 1.2,
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(
                color: isDark ? const Color(0xFF1E2638) : const Color(0xFFCBD5E1),
                width: 1.2,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(
                color: Color(0xFF6366F1),
                width: 1.5,
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),

        // Primary Action
        _buildAiActionButton(context, isDark),
        const SizedBox(height: 20),

        // Switch to Manual Mode Link
        Center(
          child: TextButton.icon(
            onPressed: () {
              HapticFeedback.selectionClick();
              setState(() => _isManualMode = true);
            },
            icon: Icon(
              Icons.tune_rounded,
              size: 17,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            ),
            label: Text(
              'Set up manually instead',
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAiActionButton(BuildContext context, bool isDark) {
    if (_hasGeneratedOrLoaded && _nameController.text.isNotEmpty) {
      return Column(
        children: [
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: _isGenerating ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                elevation: 0,
              ),
              child: Text(
                _isEditing ? 'Save Changes' : 'Save Assistant',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 40,
            child: TextButton(
              onPressed: _isGenerating ? null : _craftWithAi,
              child: Text(
                _isGenerating ? 'Crafting...' : 'Re-craft with AI',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      );
    }

    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton.icon(
        onPressed: _isGenerating ? null : _craftWithAi,
        icon: _isGenerating
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
              )
            : const Icon(Icons.auto_awesome_rounded, size: 19, color: Colors.white),
        label: Text(
          _isGenerating ? 'Crafting persona & voice...' : 'Create Assistant with AI',
          style: GoogleFonts.inter(
            fontSize: 15.5,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF6366F1),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          elevation: 0,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // MANUAL MODE: Native form fields, Adopted Voice dropdown, Save button, Revert link
  // ---------------------------------------------------------------------------
  Widget _buildManualMode(
      BuildContext context, List<VoiceProfile> allVoices, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _isEditing ? 'Edit Persona Details' : 'Manual Setup',
          style: GoogleFonts.poppins(
            fontSize: 22,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.4,
            color: isDark ? Colors.white : AppColors.lightTextPrimary,
          ),
        ),
        const SizedBox(height: 20),

        // Persona Name
        TextFormField(
          controller: _nameController,
          style: GoogleFonts.inter(
            fontSize: 15,
            color: isDark ? Colors.white : Colors.black87,
          ),
          decoration: _inputDecoration(
            context,
            labelText: 'Persona Name',
            hintText: 'e.g. Zen Master Bodhi, Coding Mentor',
            isDark: isDark,
          ),
          validator: (value) => value == null || value.trim().isEmpty
              ? 'Name is required'
              : null,
        ),
        const SizedBox(height: 16),

        // Short Description
        TextFormField(
          controller: _descController,
          style: GoogleFonts.inter(
            fontSize: 15,
            color: isDark ? Colors.white : Colors.black87,
          ),
          decoration: _inputDecoration(
            context,
            labelText: 'Short Description',
            hintText: 'e.g. A serene guide offering tranquil reflection.',
            isDark: isDark,
          ),
        ),
        const SizedBox(height: 16),

        // Adopted Voice Selector (Direct dropdown form field, no wrapper box)
        DropdownButtonFormField<String>(
          initialValue: _selectedVoiceId,
          isExpanded: true,
          dropdownColor: isDark ? const Color(0xFF131726) : Colors.white,
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
          style: GoogleFonts.inter(
            fontSize: 14.5,
            color: isDark ? Colors.white : Colors.black87,
          ),
          decoration: _inputDecoration(
            context,
            labelText: 'Adopted Voice',
            isDark: isDark,
          ),
          items: allVoices.map((voice) {
            return DropdownMenuItem<String>(
              value: voice.id,
              child: Text(
                '${voice.name} (${voice.descriptor} • ${voice.gender.name})',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
            );
          }).toList(),
          onChanged: (val) {
            if (val != null) {
              setState(() => _selectedVoiceId = val);
            }
          },
        ),
        const SizedBox(height: 16),

        // System Instruction / Prompt
        TextFormField(
          controller: _promptController,
          maxLines: 8,
          style: GoogleFonts.inter(
            fontSize: 14.5,
            height: 1.45,
            color: isDark ? Colors.white : Colors.black87,
          ),
          decoration: _inputDecoration(
            context,
            labelText: 'System Instruction / Prompt',
            hintText:
                'Define role, vocal pacing, emotional delivery, and conversational turn rules.',
            isDark: isDark,
            alignLabelWithHint: true,
          ),
          validator: (value) => value == null || value.trim().isEmpty
              ? 'System instruction is required'
              : null,
        ),
        const SizedBox(height: 24),

        // Save Button
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: _save,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              elevation: 0,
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
        ),
        const SizedBox(height: 20),

        // Revert to AI Mode Link
        Center(
          child: TextButton.icon(
            onPressed: () {
              HapticFeedback.selectionClick();
              setState(() => _isManualMode = false);
            },
            icon: const Icon(
              Icons.auto_awesome_rounded,
              size: 16,
              color: Color(0xFF818CF8),
            ),
            label: Text(
              'Switch to AI mode',
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF818CF8),
              ),
            ),
          ),
        ),
      ],
    );
  }

  InputDecoration _inputDecoration(
    BuildContext context, {
    required String labelText,
    String? hintText,
    required bool isDark,
    bool alignLabelWithHint = false,
  }) {
    return InputDecoration(
      labelText: labelText,
      hintText: hintText,
      alignLabelWithHint: alignLabelWithHint,
      filled: true,
      fillColor: isDark ? const Color(0xFF101422) : const Color(0xFFF8FAFC),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      labelStyle: GoogleFonts.inter(
        fontSize: 13.5,
        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
      ),
      hintStyle: GoogleFonts.inter(
        fontSize: 13.5,
        color: isDark ? const Color(0xFF64748B) : Colors.black38,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFF1E2638) : const Color(0xFFCBD5E1),
          width: 1.0,
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFF1E2638) : const Color(0xFFCBD5E1),
          width: 1.0,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(
          color: Color(0xFF6366F1),
          width: 1.5,
        ),
      ),
    );
  }
}
