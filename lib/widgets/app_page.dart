import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/app_colors.dart';

class PageColors {
  const PageColors(this.dark);

  factory PageColors.of(BuildContext context) =>
      PageColors(Theme.of(context).brightness == Brightness.dark);

  final bool dark;

  Color get background =>
      dark ? const Color(0xFF040407) : AppColors.lightBackground;
  Color get surface => dark ? const Color(0xFF0F1322) : Colors.white;
  Color get inset => dark ? const Color(0xFF0A0D16) : const Color(0xFFF1F5F9);
  Color get border => dark ? const Color(0xFF252D41) : const Color(0xFFDBE2EC);
  Color get text => dark ? Colors.white : const Color(0xFF171B2C);
  Color get muted => dark ? const Color(0xFF9CAAC0) : const Color(0xFF53627A);
  Color get accent => dark ? const Color(0xFFA5B4FC) : const Color(0xFF4338CA);
  Color get accentSurface =>
      dark ? const Color(0xFF202448) : const Color(0xFFEEF0FF);
  Color get danger => dark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C);

  TextStyle get heading => GoogleFonts.poppins(
    fontSize: 21,
    fontWeight: FontWeight.w700,
    color: text,
    letterSpacing: -0.3,
  );

  TextStyle get label =>
      GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w600, color: text);
  TextStyle get body =>
      GoogleFonts.inter(fontSize: 14, height: 1.5, color: text);
  TextStyle get supporting =>
      GoogleFonts.inter(fontSize: 13, height: 1.45, color: muted);
  TextStyle get caption => GoogleFonts.inter(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    color: muted,
  );
}

class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    required this.title,
    required this.body,
    this.titleWidget,
    this.onBack,
    this.actions = const [],
    this.footer,
    this.floatingActionButton,
    this.maxWidth = 680,
  });

  static const contentPadding = EdgeInsets.fromLTRB(16, 12, 16, 24);

  final String title;
  final Widget? titleWidget;
  final VoidCallback? onBack;
  final Widget body;
  final List<Widget> actions;
  final Widget? footer;
  final Widget? floatingActionButton;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final theme = Theme.of(context);
    final router = GoRouter.maybeOf(context);
    final navigator = Navigator.maybeOf(context);
    final canPop = router?.canPop() ?? navigator?.canPop() ?? false;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );
    final outline = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: colors.border),
    );
    final actionText = GoogleFonts.inter(
      fontSize: 14,
      fontWeight: FontWeight.w600,
    );

    return Theme(
      data: theme.copyWith(
        dividerColor: colors.border,
        iconTheme: IconThemeData(color: colors.muted),
        inputDecorationTheme: InputDecorationThemeData(
          filled: true,
          fillColor: colors.surface,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 15,
          ),
          hintStyle: colors.supporting,
          labelStyle: colors.supporting,
          prefixIconColor: colors.muted,
          suffixIconColor: colors.muted,
          border: outline,
          enabledBorder: outline,
          focusedBorder: outline,
          errorBorder: outline.copyWith(
            borderSide: BorderSide(color: colors.danger),
          ),
          focusedErrorBorder: outline.copyWith(
            borderSide: BorderSide(color: colors.danger),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF4F46E5),
            foregroundColor: Colors.white,
            textStyle: actionText,
            shape: shape,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            minimumSize: const Size(0, 48),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: colors.text,
            backgroundColor: colors.surface,
            side: BorderSide(color: colors.border),
            textStyle: actionText,
            shape: shape,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            minimumSize: const Size(0, 48),
          ),
        ),
        segmentedButtonTheme: SegmentedButtonThemeData(
          style: ButtonStyle(
            textStyle: WidgetStatePropertyAll(actionText),
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? colors.accent
                  : colors.muted,
            ),
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? colors.accentSurface
                  : colors.surface,
            ),
            side: WidgetStatePropertyAll(BorderSide(color: colors.border)),
            shape: WidgetStatePropertyAll(shape),
            minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
          ),
        ),
      ),
      child: Scaffold(
        backgroundColor: colors.background,
        floatingActionButton: floatingActionButton,
        body: Stack(
          children: [
            const PageGlow(),
            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                        child: Row(
                          children: [
                            if (onBack != null || canPop) ...[
                              PageIconButton(
                                icon: Icons.arrow_back_rounded,
                                tooltip: MaterialLocalizations.of(
                                  context,
                                ).backButtonTooltip,
                                onPressed:
                                    onBack ??
                                    (router != null
                                        ? router.pop
                                        : () => navigator?.maybePop()),
                              ),
                              const SizedBox(width: 10),
                            ],
                            Expanded(
                              child:
                                  titleWidget ??
                                  Semantics(
                                    header: true,
                                    child: Text(
                                      title,
                                      style: colors.heading,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                            ),
                            for (final action in actions) ...[
                              const SizedBox(width: 4),
                              action,
                            ],
                          ],
                        ),
                      ),
                      Expanded(child: body),
                      if (footer != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                          child: footer!,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PageGlow extends StatelessWidget {
  const PageGlow({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = PageColors.of(context).dark;
    return Positioned(
      top: -120,
      left: 0,
      right: 0,
      height: 380,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                dark ? const Color(0x144338CA) : const Color(0x1F818CF8),
                dark ? const Color(0x086D28D9) : const Color(0x0FA78BFA),
                Colors.transparent,
              ],
              stops: const [0, 0.55, 1],
            ),
          ),
        ),
      ),
    );
  }
}

class PageIconButton extends StatelessWidget {
  const PageIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      style: IconButton.styleFrom(
        foregroundColor: color ?? colors.muted,
        backgroundColor: colors.surface,
        side: BorderSide(color: colors.border),
        minimumSize: const Size(44, 44),
      ),
    );
  }
}

class PagePanel extends StatelessWidget {
  const PagePanel({
    super.key,
    required this.child,
    this.onTap,
    this.selected = false,
    this.padding = const EdgeInsets.all(14),
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool selected;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return Semantics(
      selected: selected ? true : null,
      child: Material(
        color: selected ? colors.accentSurface : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected
                ? colors.accent.withValues(alpha: 0.65)
                : colors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class PageIcon extends StatelessWidget {
  const PageIcon(this.icon, {super.key, this.selected = false});

  final IconData icon;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return Container(
      width: 38,
      height: 38,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? colors.accentSurface : colors.inset,
        border: Border.all(color: colors.border),
      ),
      child: Icon(
        icon,
        color: selected ? colors.accent : colors.muted,
        size: 19,
      ),
    );
  }
}

class PageSectionLabel extends StatelessWidget {
  const PageSectionLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
      child: Semantics(
        header: true,
        child: Text(label, style: PageColors.of(context).label),
      ),
    );
  }
}

class PageMessage extends StatelessWidget {
  const PageMessage({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PageIcon(icon, selected: true),
            const SizedBox(height: 14),
            Text(title, style: colors.label, textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(
                message!,
                style: colors.supporting,
                textAlign: TextAlign.center,
              ),
            ],
            if (action != null) ...[const SizedBox(height: 12), action!],
          ],
        ),
      ),
    );
  }
}

class PageConfirmationDialog extends StatelessWidget {
  const PageConfirmationDialog({
    super.key,
    required this.title,
    required this.message,
    required this.confirmLabel,
  });

  final String title;
  final String message;
  final String confirmLabel;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    return AlertDialog(
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.border),
      ),
      title: Text(title, style: colors.heading),
      content: Text(message, style: colors.body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: TextButton.styleFrom(foregroundColor: colors.danger),
          child: Text(confirmLabel),
        ),
      ],
    );
  }
}
