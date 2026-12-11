import 'package:flutter/material.dart';

import 'app_page.dart';

class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.selected = false,
    this.iconSelected,
    this.grouped = false,
    this.titleMaxLines = 1,
    this.subtitleMaxLines,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool selected;
  final bool? iconSelected;
  final bool grouped;
  final int titleMaxLines;
  final int? subtitleMaxLines;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          PageIcon(icon, selected: iconSelected ?? selected),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: titleMaxLines,
                  overflow: TextOverflow.ellipsis,
                  style: colors.label,
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    maxLines: subtitleMaxLines,
                    overflow: subtitleMaxLines != null
                        ? TextOverflow.ellipsis
                        : null,
                    style: colors.supporting,
                  ),
                ],
              ],
            ),
          ),
          if (selected || trailing != null) ...[
            const SizedBox(width: 10),
            trailing ??
                Icon(Icons.check_rounded, color: colors.accent, size: 20),
          ],
        ],
      ),
    );
    if (grouped) return InkWell(onTap: onTap, child: row);
    return PagePanel(
      selected: selected,
      onTap: onTap,
      padding: EdgeInsets.zero,
      child: row,
    );
  }
}
