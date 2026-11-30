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
    this.grouped = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool selected;
  final bool grouped;

  @override
  Widget build(BuildContext context) {
    final colors = PageColors.of(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          PageIcon(icon, selected: selected),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: colors.label),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(subtitle!, style: colors.supporting),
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
