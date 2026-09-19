import 'dart:math';
import 'package:flutter/material.dart';
import 'package:velora/theme/app_colors.dart';

class AudioWaveBar extends StatefulWidget {
  final double amplitude;
  final int barCount;
  final bool isActive;

  const AudioWaveBar({
    super.key,
    this.amplitude = 0.0,
    this.barCount = 5,
    this.isActive = false,
  });

  @override
  State<AudioWaveBar> createState() => _AudioWaveBarState();
}

class _AudioWaveBarState extends State<AudioWaveBar> {
  final Random _random = Random();
  late List<double> _offsets;

  @override
  void initState() {
    super.initState();
    _offsets = List.generate(widget.barCount, (index) => _random.nextDouble());
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: List.generate(widget.barCount, (index) {
        double height = 4.0; 
        if (widget.isActive) {
          final offsetMultiplier = 0.5 + (_offsets[index] * 0.5);
          height = 4.0 + (16.0 * widget.amplitude * offsetMultiplier);
        }

        return Padding(
          padding: EdgeInsets.only(right: index == widget.barCount - 1 ? 0.0 : 2.0),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            width: 3.0,
            height: height.clamp(4.0, 20.0),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2.0),
              gradient: const LinearGradient(
                colors: [AppColors.primary, AppColors.secondary],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
        );
      }),
    );
  }
}
