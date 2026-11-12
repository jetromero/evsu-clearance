import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'initials_avatar.dart';

/// A compact tonal row that can grow for large accessibility text.
class StaffRow extends StatelessWidget {
  const StaffRow({
    super.key,
    required this.name,
    required this.subtitle,
    required this.onTap,
    this.trailing,
    this.avatar,
  });
  final String name;
  final Widget subtitle;
  final Widget? trailing;
  final Widget? avatar;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    minTileHeight: AppTheme.compactRowHeight,
    minVerticalPadding: AppTheme.compactRowVerticalPadding,
    leading: avatar ?? InitialsAvatar(name: name),
    title: Text(
      name,
      style: AppTheme.listRowTitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    subtitleTextStyle: AppTheme.listRowSubtitle,
    subtitle: subtitle,
    trailing: trailing ?? const Icon(Icons.chevron_right),
    onTap: onTap,
  );
}

// Existing callers retain the same callback and data contract.
typedef CompactListRow = StaffRow;
