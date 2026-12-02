/// Supported Gemini Live API models selectable by the user.
class LiveModelOption {
  final String id;
  final String apiModelId;
  final String name;
  final String subtitle;
  final String? badge;
  final bool supportsThinkingConfig;

  const LiveModelOption({
    required this.id,
    required this.apiModelId,
    required this.name,
    required this.subtitle,
    this.badge,
    this.supportsThinkingConfig = false,
  });

  static const String defaultId = 'gemini-4-live';

  static const LiveModelOption gemini4Live = LiveModelOption(
    id: 'gemini-4-live',
    apiModelId: 'models/gemini-4-live',
    name: 'Gemini 4 Live',
    subtitle: 'Flagship ultra-low-latency voice, native audio reasoning & new voices',
    badge: 'New',
    supportsThinkingConfig: true,
  );

  static const LiveModelOption gemini38Live = LiveModelOption(
    id: 'gemini-3.8-live',
    apiModelId: 'models/gemini-3.8-live',
    name: 'Gemini 3.8 Live',
    subtitle: 'Fast, proven real-time voice conversation model',
  );

  static const List<LiveModelOption> all = [
    gemini4Live,
    gemini38Live,
  ];

  static LiveModelOption byId(String id) {
    final normalized = id.startsWith('models/') ? id.substring(7) : id;
    for (final model in all) {
      if (model.id == normalized) return model;
    }
    return gemini4Live;
  }
}
