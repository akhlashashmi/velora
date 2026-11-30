import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/voice_profile.dart';
import '../providers/settings_provider.dart';
import '../providers/session_provider.dart';
import '../services/voice_preview_service.dart';
import '../widgets/app_page.dart';
import '../widgets/app_action_button.dart';
import '../widgets/app_snackbar.dart';
import '../widgets/voice_profile_card.dart';

class VoiceSelectionScreen extends ConsumerStatefulWidget {
  const VoiceSelectionScreen({super.key});

  @override
  ConsumerState<VoiceSelectionScreen> createState() =>
      _VoiceSelectionScreenState();
}

class _VoiceSelectionScreenState extends ConsumerState<VoiceSelectionScreen>
    with TickerProviderStateMixin {
  VoiceGender? _tab;
  late final VoicePreviewService _preview;
  late final ScrollController _scrollController;
  late final FloatingHeaderSnapConfiguration _snapConfig;

  @override
  void initState() {
    super.initState();
    _preview = ref.read(voicePreviewServiceProvider);
    _scrollController = ScrollController();
    _snapConfig = FloatingHeaderSnapConfiguration(
      curve: Curves.easeOutCubic,
      duration: const Duration(milliseconds: 260),
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    unawaited(_preview.stop());
    super.dispose();
  }

  Future<void> _playPreview(VoiceProfile profile) async {
    if (_preview.voiceId == profile.id) {
      await _preview.stop();
      return;
    }
    if (ref.read(sessionProvider).isSessionActive) return;
    final apiKey = ref.read(apiKeyProvider) ?? '';
    if (apiKey.trim().isEmpty) {
      AppSnackbar.showError(
        context,
        'Add your Gemini API key to hear voice previews.',
        actionLabel: 'Enter key',
        onAction: () => context.push('/settings/api-key'),
      );
      return;
    }
    await _preview.play(
      voice: profile,
      apiKey: apiKey,
      language: ref.read(languageProvider),
    );
  }

  void _onTabChanged(Set<VoiceGender?> selection) {
    final next = selection.single;
    if (next == _tab) return;
    unawaited(_preview.stop());
    setState(() => _tab = next);
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      unawaited(
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedId = ref.watch(selectedVoiceIdProvider);
    final callActive = ref.watch(
      sessionProvider.select((state) => state.isSessionActive),
    );
    final profiles = _tab == null
        ? VoiceProfile.all
        : VoiceProfile.getByGender(_tab!);
    final colors = PageColors.of(context);
    final tabKeyPrefix = _tab?.name ?? 'all';

    return ListenableBuilder(
      listenable: _preview,
      builder: (context, _) => AppPage(
        title: 'Assistant voice',
        footer: AppActionButton(onPressed: () => context.pop(), label: 'Done'),
        body: CustomScrollView(
          controller: _scrollController,
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            SliverPersistentHeader(
              floating: true,
              delegate: _TabBarHeaderDelegate(
                selected: _tab,
                vsync: this,
                snapConfig: _snapConfig,
                onSelectionChanged: _onTabChanged,
              ),
            ),
            if (callActive)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'End your call to hear voice previews.',
                      style: colors.supporting,
                    ),
                  ),
                ),
              ),
            if (_preview.error != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Text(
                    _preview.error!,
                    style: colors.supporting.copyWith(color: colors.danger),
                  ),
                ),
              ),
            SliverPadding(
              padding: AppPage.contentPadding,
              sliver: SliverList.separated(
                itemCount: profiles.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final profile = profiles[index];
                  return _StaggeredCardEntrance(
                    key: ValueKey('${tabKeyPrefix}_${profile.id}'),
                    index: index,
                    child: VoiceProfileCard(
                      profile: profile,
                      isSelected: selectedId == profile.id,
                      isPreviewing: _preview.voiceId == profile.id,
                      isLoading:
                          _preview.voiceId == profile.id && _preview.loading,
                      onPreview: callActive
                          ? null
                          : () => _playPreview(profile),
                      onTap: () => ref
                          .read(settingsProvider.notifier)
                          .updateVoiceId(profile.id),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabBarHeaderDelegate extends SliverPersistentHeaderDelegate {
  _TabBarHeaderDelegate({
    required this.selected,
    required this.vsync,
    required this.snapConfig,
    required this.onSelectionChanged,
  });

  static const double _height = 64;

  final VoiceGender? selected;
  @override
  final TickerProvider vsync;
  final FloatingHeaderSnapConfiguration snapConfig;
  final ValueChanged<Set<VoiceGender?>> onSelectionChanged;

  @override
  double get minExtent => 0;

  @override
  double get maxExtent => _height;

  @override
  FloatingHeaderSnapConfiguration? get snapConfiguration => snapConfig;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final progress = (shrinkOffset / _height).clamp(0.0, 1.0);
    final eased = Curves.easeOutCubic.transform(progress);
    final opacity = (1.0 - Curves.easeIn.transform(progress)).clamp(0.0, 1.0);
    final scale = 1.0 - (0.06 * eased);
    final translateY = -12.0 * eased;

    return ClipRect(
      child: OverflowBox(
        minHeight: _height,
        maxHeight: _height,
        alignment: Alignment.topCenter,
        child: IgnorePointer(
          ignoring: progress > 0.65,
          child: Transform.translate(
            offset: Offset(0, translateY),
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.center,
              child: Opacity(
                opacity: opacity,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: SegmentedButton<VoiceGender?>(
                    expandedInsets: EdgeInsets.zero,
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: null, label: Text('All')),
                      ButtonSegment(
                        value: VoiceGender.male,
                        label: Text('Male'),
                      ),
                      ButtonSegment(
                        value: VoiceGender.female,
                        label: Text('Female'),
                      ),
                    ],
                    selected: {selected},
                    onSelectionChanged: onSelectionChanged,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _TabBarHeaderDelegate oldDelegate) =>
      oldDelegate.selected != selected ||
      oldDelegate.vsync != vsync ||
      oldDelegate.snapConfig != snapConfig;
}

class _StaggeredCardEntrance extends StatelessWidget {
  const _StaggeredCardEntrance({
    super.key,
    required this.index,
    required this.child,
  });

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final delayMs = index.clamp(0, 8) * 28;
    const baseMs = 280;
    final totalMs = baseMs + delayMs;
    final start = delayMs / totalMs;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: totalMs),
      curve: Interval(start, 1.0, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - value)),
          child: Transform.scale(
            scale: 0.975 + 0.025 * value,
            alignment: Alignment.center,
            child: child,
          ),
        ),
      ),
    );
  }
}
