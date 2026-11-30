import 'package:flutter/material.dart';

import '../models/voice_profile.dart';
import 'app_page.dart';
import 'settings_tile.dart';

class VoiceProfileCard extends StatelessWidget {
  const VoiceProfileCard({
    super.key,
    required this.profile,
    required this.isSelected,
    required this.onTap,
    required this.onPreview,
    this.isPreviewing = false,
    this.isLoading = false,
  });

  final VoiceProfile profile;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback? onPreview;
  final bool isPreviewing;
  final bool isLoading;

  @override
  Widget build(BuildContext context) => SettingsTile(
    icon: Icons.graphic_eq_rounded,
    title: profile.name,
    subtitle: profile.personality,
    selected: isSelected,
    onTap: onTap,
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutBack,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(scale: animation, child: child),
          ),
          child: isSelected
              ? Icon(
                  Icons.check_rounded,
                  key: const ValueKey('selected'),
                  color: PageColors.of(context).accent,
                  size: 18,
                )
              : const SizedBox.shrink(key: ValueKey('unselected')),
        ),
        IconButton(
          tooltip: isPreviewing
              ? 'Stop ${profile.name} preview'
              : 'Preview ${profile.name}',
          onPressed: onPreview,
          color: PageColors.of(context).accent,
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            switchInCurve: Curves.easeOutBack,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(scale: animation, child: child),
            ),
            child: isLoading
                ? const SizedBox(
                    key: ValueKey('loading'),
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    isPreviewing ? Icons.stop_rounded : Icons.play_arrow_rounded,
                    key: ValueKey(isPreviewing ? 'stop' : 'play'),
                    size: 24,
                  ),
          ),
        ),
      ],
    ),
  );
}
