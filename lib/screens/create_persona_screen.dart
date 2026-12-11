import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/persona.dart';
import '../models/voice_profile.dart';
import '../providers/settings_provider.dart';
import '../services/error_service.dart';
import '../services/persona_generator_service.dart';
import '../widgets/app_page.dart';
import '../widgets/app_action_button.dart';
import '../widgets/app_snackbar.dart';
import '../widgets/floating_scroll_header.dart';
import '../widgets/settings_tile.dart';
import 'voice_selection_screen.dart';

class CreatePersonaScreen extends ConsumerStatefulWidget {
  final Persona? personaToEdit;

  const CreatePersonaScreen({super.key, this.personaToEdit});

  @override
  ConsumerState<CreatePersonaScreen> createState() =>
      _CreatePersonaScreenState();
}

class _CreatePersonaScreenState extends ConsumerState<CreatePersonaScreen>
    with TickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  late final ScrollController _scrollController;
  late final FloatingHeaderSnapConfiguration _snapConfig;
  late final TextEditingController _behaviorController;
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  late final TextEditingController _promptController;

  late String _selectedVoiceId;
  late String _selectedIconName;
  late ResponseLength _selectedResponseLength;
  late final bool _isEditing;
  late final bool _isPreset;

  bool _isGenerating = false;
  bool _hasGeneratedOrLoaded = false;
  bool _isManualMode = false;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _snapConfig = FloatingHeaderSnapConfiguration(
      curve: Curves.easeOutCubic,
      duration: const Duration(milliseconds: 260),
    );
    final toEdit = widget.personaToEdit;
    _isEditing = toEdit != null;
    _isPreset = _isEditing && Persona.presets.any((p) => p.id == toEdit!.id);

    _behaviorController = TextEditingController(
      text: toEdit?.description ?? '',
    );
    _nameController = TextEditingController(text: toEdit?.name ?? '');
    _descController = TextEditingController(text: toEdit?.description ?? '');
    _promptController = TextEditingController(text: toEdit?.systemPrompt ?? '');
    _selectedVoiceId = toEdit?.defaultVoiceId ?? 'ursa';
    _selectedIconName = toEdit?.iconName ?? 'chat';
    _selectedResponseLength = toEdit?.responseLength ?? ResponseLength.short;

    _hasGeneratedOrLoaded = _isEditing;
  }

  @override
  void dispose() {
    _scrollController.dispose();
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
      final preferGemini4Voices =
          ref.read(selectedModelProvider).id == 'gemini-4-live';
      final result = await PersonaGeneratorService.craftPersona(
        apiKey: apiKey,
        userInput: promptInput,
        existingDraftName: _nameController.text,
        existingDraftPrompt: _promptController.text,
        responseLength: _selectedResponseLength,
        preferGemini4Voices: preferGemini4Voices,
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
    if (!_isManualMode &&
        !_hasGeneratedOrLoaded &&
        _nameController.text.trim().isEmpty) {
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
      final id =
          widget.personaToEdit?.id ??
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
        responseLength: _selectedResponseLength,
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

  Future<void> _confirmReset() async {
    final preset = widget.personaToEdit;
    if (!_isPreset || preset == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => PageConfirmationDialog(
        title: 'Reset ${preset.name}?',
        message: 'Restore the original prompt and voice for this preset.',
        confirmLabel: 'Reset to default',
      ),
    );

    if (confirmed != true || !mounted) return;
    await ref.read(settingsProvider.notifier).resetPresetToDefault(preset.id);
    if (!mounted) return;
    AppSnackbar.showSuccess(
      context,
      'Reset "${preset.name}" to default preset.',
    );
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final hasDraft = _hasGeneratedOrLoaded && _nameController.text.isNotEmpty;
    final canSave = _isManualMode || hasDraft;
    return Stack(
      children: [
        AppPage(
          title: _isEditing ? 'Edit persona' : 'New persona',
      actions: [
        if (_isPreset)
          PageIconButton(
            icon: Icons.restart_alt_rounded,
            tooltip: 'Reset to preset default',
            onPressed: _isGenerating ? null : _confirmReset,
          ),
      ],
      footer: AppActionButton(
        onPressed: _isGenerating ? null : (canSave ? _save : _craftWithAi),
        label: _isGenerating
            ? 'Generating…'
            : (canSave ? 'Save persona' : 'Generate persona'),
      ),
      body: Form(
        key: _formKey,
        child: CustomScrollView(
          controller: _scrollController,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            SliverPersistentHeader(
              floating: true,
              delegate: FloatingScrollHeaderDelegate(
                vsync: this,
                snapConfig: _snapConfig,
                rebuildKey: _isManualMode,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: SegmentedButton<bool>(
                    expandedInsets: EdgeInsets.zero,
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: false, label: Text('AI assisted')),
                      ButtonSegment(value: true, label: Text('Manual')),
                    ],
                    selected: {_isManualMode},
                    onSelectionChanged: _isGenerating
                        ? null
                        : (selection) {
                            HapticFeedback.selectionClick();
                            setState(() => _isManualMode = selection.single);
                            if (_scrollController.hasClients &&
                                _scrollController.offset > 0) {
                              unawaited(
                                _scrollController.animateTo(
                                  0,
                                  duration: const Duration(milliseconds: 300),
                                  curve: Curves.easeOutCubic,
                                ),
                              );
                            }
                          },
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: AppPage.contentPadding,
              sliver: SliverList(
                delegate: SliverChildListDelegate(
                  _isManualMode
                      ? _manualFields(colors)
                      : _aiAssistedFields(colors, hasDraft),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
        if (_isGenerating) _GeneratingOverlay(colors: colors),
      ],
    );
  }

  List<Widget> _aiAssistedFields(PageColors colors, bool hasDraft) {
    final items = <Widget>[
      const PageSectionLabel('Assistant behavior'),
      TextField(
        controller: _behaviorController,
        enabled: !_isGenerating,
        minLines: 4,
        maxLines: 8,
        style: colors.body,
        decoration: InputDecoration(
          hintText: _isEditing
              ? 'Describe what you want to change'
              : 'For example, a calm tutor who walks me through one idea at a time.',
        ),
      ),
      const SizedBox(height: 16),
      const PageSectionLabel('Response length'),
      _responseLengthSelector(),
      if (hasDraft) ...[
        const SizedBox(height: 16),
        PagePanel(
          onTap: _isGenerating ? null : _pickVoice,
          child: Row(
            children: [
              const PageIcon(
                Icons.record_voice_over_outlined,
                selected: true,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_nameController.text, style: colors.label),
                    const SizedBox(height: 3),
                    Text(
                      _voiceSummary(VoiceProfile.getById(_selectedVoiceId)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: colors.supporting,
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.muted),
            ],
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: _isGenerating ? null : _craftWithAi,
          child: const Text('Regenerate'),
        ),
      ],
    ];

    return [
      for (var i = 0; i < items.length; i++)
        StaggeredCardEntrance(
          key: ValueKey('ai_$i'),
          index: i,
          child: items[i],
        ),
    ];
  }

  Future<void> _pickVoice() async {
    HapticFeedback.selectionClick();
    await Navigator.of(context).push<VoiceProfile>(
      MaterialPageRoute(
        builder: (_) => VoiceSelectionScreen(
          initialVoiceId: _selectedVoiceId,
          onVoiceSelected: (voice) {
            if (!mounted) return;
            setState(() => _selectedVoiceId = voice.id);
          },
        ),
      ),
    );
  }

  String _voiceSummary(VoiceProfile voice) {
    final gender = voice.gender == VoiceGender.male ? 'Male' : 'Female';
    final parts = <String>[
      voice.name,
      gender,
      voice.descriptor,
      if (voice.requiresGemini4) 'Gemini 4',
      if (voice.isPremium) 'Paid',
    ];
    return parts.join(' · ');
  }

  List<Widget> _manualFields(PageColors colors) {
    final selectedVoice = VoiceProfile.getById(_selectedVoiceId);
    final selectedGender = selectedVoice.gender == VoiceGender.male
        ? 'Male'
        : 'Female';
    final selectedTags = <String>[
      selectedGender,
      selectedVoice.descriptor,
      if (selectedVoice.requiresGemini4) 'Gemini 4',
      if (selectedVoice.isPremium) 'Paid',
    ];

    final fields = [
      const PageSectionLabel('Name'),
      TextFormField(
        controller: _nameController,
        style: colors.body,
        decoration: const InputDecoration(hintText: 'Name your persona'),
        validator: (value) =>
            value == null || value.trim().isEmpty ? 'Name is required' : null,
      ),
      const SizedBox(height: 16),
      const PageSectionLabel('Description'),
      TextFormField(
        controller: _descController,
        style: colors.body,
        maxLines: 2,
        decoration: const InputDecoration(hintText: 'Summarize the persona'),
      ),
      const SizedBox(height: 16),
      const PageSectionLabel('Voice'),
      SettingsTile(
        icon: Icons.graphic_eq_rounded,
        title: selectedVoice.name,
        subtitle: selectedTags.join(' · '),
        onTap: _isGenerating ? null : _pickVoice,
      ),
      const SizedBox(height: 16),
      const PageSectionLabel('Response length'),
      _responseLengthSelector(),
      const SizedBox(height: 16),
      const PageSectionLabel('Instructions'),
      TextFormField(
        controller: _promptController,
        minLines: 5,
        maxLines: 10,
        style: colors.body,
        decoration: const InputDecoration(
          hintText: 'Set the role, tone, and conversation rules.',
        ),
        validator: (value) => value == null || value.trim().isEmpty
            ? 'System instruction is required'
            : null,
      ),
    ];

    return [
      for (var i = 0; i < fields.length; i++)
        StaggeredCardEntrance(
          key: ValueKey('manual_$i'),
          index: i,
          child: fields[i],
        ),
    ];
  }

  Widget _responseLengthSelector() {
    return SegmentedButton<ResponseLength>(
      key: const ValueKey('persona-response-length'),
      expandedInsets: EdgeInsets.zero,
      showSelectedIcon: false,
      segments: [
        for (final length in ResponseLength.values)
          ButtonSegment(value: length, label: Text(length.label)),
      ],
      selected: {_selectedResponseLength},
      onSelectionChanged: _isGenerating
          ? null
          : (selection) {
              HapticFeedback.selectionClick();
              setState(() => _selectedResponseLength = selection.single);
            },
    );
  }
}

class _GeneratingOverlay extends StatelessWidget {
  const _GeneratingOverlay({required this.colors});

  final PageColors colors;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          color: colors.background.withValues(alpha: colors.dark ? 0.55 : 0.65),
          child: Center(
            child: SizedBox(
              width: 64,
              height: 64,
              child: CircularProgressIndicator(
                color: colors.accent,
                strokeWidth: 4,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
