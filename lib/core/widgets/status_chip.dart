import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

enum ClearanceStatus { approved, pending, rejected, notReached }

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status});

  final ClearanceStatus status;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<ClearanceStatusColors>()!;
    final (label, icon, color) = switch (status) {
      ClearanceStatus.approved => (
        'Approved',
        Icons.check_circle_outline,
        colors.approved,
      ),
      ClearanceStatus.pending => ('Pending', Icons.schedule, colors.pending),
      ClearanceStatus.rejected => (
        'Rejected',
        Icons.cancel_outlined,
        colors.rejected,
      ),
      ClearanceStatus.notReached => (
        'Not yet reached',
        Icons.remove_circle_outline,
        colors.notReached,
      ),
    };
    return Chip(
      avatar: Icon(icon, size: 20, color: color),
      label: Text(label),
      labelStyle: Theme.of(
        context,
      ).textTheme.labelLarge?.copyWith(color: color),
      backgroundColor: color.withValues(alpha: 0.10),
    );
  }
}
