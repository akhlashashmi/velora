import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../providers/settings_provider.dart';
import '../widgets/app_page.dart';
import '../widgets/app_action_button.dart';
import '../widgets/app_snackbar.dart';

class ApiKeyScreen extends ConsumerStatefulWidget {
  const ApiKeyScreen({super.key});

  @override
  ConsumerState<ApiKeyScreen> createState() => _ApiKeyScreenState();
}

class _ApiKeyScreenState extends ConsumerState<ApiKeyScreen> {
  late final TextEditingController _controller;
  bool _obscured = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: ref.read(apiKeyProvider));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _launchUrl() async {
    final url = Uri.parse('https://aistudio.google.com/apikey');
    if (!await launchUrl(url) && mounted) {
      AppSnackbar.showError(context, 'Could not open Google AI Studio.');
    }
  }

  Future<void> _save() async {
    final key = _controller.text.trim();
    setState(() => _saving = true);
    try {
      await ref.read(settingsProvider.notifier).updateApiKey(key);
      if (!mounted) return;
      AppSnackbar.showSuccess(
        context,
        key.isEmpty ? 'API key removed.' : 'API key saved.',
      );
      context.pop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.showError(context, 'Could not save the API key.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return AppPage(
      title: 'Gemini API key',
      footer: AppActionButton(
        onPressed: _saving ? null : _save,
        label: _saving ? 'Saving…' : 'Save key',
      ),
      body: ListView(
        padding: AppPage.contentPadding,
        children: [
          PagePanel(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PageIcon(Icons.key_rounded, selected: true),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Use a key from Google AI Studio to start voice calls. Velora stores it securely on this device.',
                    style: colors.body,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const PageSectionLabel('API key'),
          TextField(
            controller: _controller,
            obscureText: _obscured,
            autocorrect: false,
            enableSuggestions: false,
            enabled: !_saving,
            style: colors.body,
            decoration: InputDecoration(
              hintText: 'Enter your API key',
              suffixIcon: IconButton(
                tooltip: _obscured ? 'Show key' : 'Hide key',
                icon: Icon(
                  _obscured
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
                onPressed: () => setState(() => _obscured = !_obscured),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _launchUrl,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                minimumSize: const Size(0, 40),
              ),
              icon: const Icon(Icons.open_in_new_rounded, size: 17),
              label: const Text('Get an API key'),
            ),
          ),
        ],
      ),
    );
  }
}
