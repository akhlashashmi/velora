import 'package:flutter/material.dart';
import 'package:velora/theme/app_colors.dart';

class MicButton extends StatefulWidget {
  final VoidCallback onPressed;
  final bool isActive;
  final bool isConnecting;

  const MicButton({
    super.key,
    required this.onPressed,
    this.isActive = false,
    this.isConnecting = false,
  });

  @override
  State<MicButton> createState() => _MicButtonState();
}

class _MicButtonState extends State<MicButton> with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
    if (widget.isActive && !widget.isConnecting) {
      _pulseController.repeat();
    }
  }

  @override
  void didUpdateWidget(MicButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive != oldWidget.isActive || widget.isConnecting != oldWidget.isConnecting) {
      if (widget.isActive && !widget.isConnecting) {
        _pulseController.repeat();
      } else {
        _pulseController.stop();
        _pulseController.reset();
      }
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    
    return GestureDetector(
      onTap: widget.isConnecting ? null : widget.onPressed,
      child: SizedBox(
        width: 100, // Extra space for the pulse
        height: 100,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (widget.isActive && !widget.isConnecting)
              AnimatedBuilder(
                animation: _pulseController,
                builder: (context, child) {
                  return Container(
                    width: 72 + (_pulseController.value * 28),
                    height: 72 + (_pulseController.value * 28),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: (1.0 - _pulseController.value).clamp(0.0, 1.0)),
                        width: 2.0,
                      ),
                    ),
                  );
                },
              ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isDark ? AppColors.darkCard : Colors.white,
                border: Border.all(
                  color: widget.isActive
                      ? AppColors.primary
                      : (isDark ? AppColors.darkCardBorder : Colors.grey.shade300),
                  width: widget.isActive ? 2.0 : 1.0,
                ),
                boxShadow: widget.isActive
                    ? [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.5),
                          blurRadius: 16.0,
                          spreadRadius: 2.0,
                        )
                      ]
                    : [],
              ),
              child: Center(
                child: widget.isConnecting
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.0,
                          valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
                        ),
                      )
                    : Icon(
                        Icons.mic,
                        size: 32,
                        color: widget.isActive
                            ? AppColors.primary
                            : (isDark ? Colors.white : Colors.black),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
