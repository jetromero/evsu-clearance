import 'design_widgets.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

enum ClearanceStatus { approved, pending, rejected, notReached }

extension ClearanceStatusVisuals on ClearanceStatus {
  IconData get icon => switch (this) {
    ClearanceStatus.approved => Icons.check_circle_outline,
    ClearanceStatus.pending => Icons.schedule,
    ClearanceStatus.rejected => Icons.cancel_outlined,
    ClearanceStatus.notReached => Icons.remove_circle_outline,
  };

  Color color(BuildContext context) {
    final colors = Theme.of(context).extension<ClearanceStatusColors>()!;
    return switch (this) {
      ClearanceStatus.approved => colors.approved,
      ClearanceStatus.pending => colors.pending,
      ClearanceStatus.rejected => colors.rejected,
      ClearanceStatus.notReached => colors.notReached,
    };
  }
}

class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.status, this.label, this.icon});
  final ClearanceStatus status;
  final String? label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final defaultLabel = switch (status) {
      ClearanceStatus.approved => 'Approved',
      ClearanceStatus.pending => 'Pending',
      ClearanceStatus.rejected => 'Rejected',
      ClearanceStatus.notReached => 'Not yet reached',
    };
    return StatusIndicator(
      status: switch (status) {
        ClearanceStatus.approved => 'completed',
        ClearanceStatus.rejected => 'rejected',
        ClearanceStatus.notReached => 'not_reached',
        _ => 'in_progress',
      },
      label: label ?? defaultLabel,
    );
  }
}
