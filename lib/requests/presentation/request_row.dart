import '../../core/widgets/design_widgets.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/status_badge.dart';

/// A flat, two-line row shared by all executive request lists.
class RequestRow extends StatelessWidget {
  const RequestRow({
    super.key,
    required this.name,
    required this.reference,
    required this.program,
    required this.studentType,
    required this.status,
    required this.onTap,
    this.waitingLabel,
    this.overdue = false,
  });
  final String name, reference, program, studentType, status;
  final VoidCallback onTap;
  final String? waitingLabel;
  final bool overdue;

  static String statusLabel(String status) => switch (status) {
    'submitted' => 'To verify',
    'in_progress' => 'In progress',
    'awaiting_final_confirmation' => 'To confirm',
    'completed' => 'Completed',
    'released' => 'Released',
    'rejected' => 'Rejected',
    'voided' => 'Voided',
    _ => 'Unavailable',
  };
  static ClearanceStatus statusVisual(String status) => switch (status) {
    'completed' || 'released' => ClearanceStatus.approved,
    'rejected' => ClearanceStatus.rejected,
    _ => ClearanceStatus.pending,
  };

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            overlayColor: WidgetStatePropertyAll(AppTheme.requestPressTint),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppTheme.requestRowMinHeight,
              ),
              child: Padding(
                padding: AppTheme.requestRowPadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            style: AppTheme.listRowTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 12),
                        if (waitingLabel != null)
                          Semantics(
                            label: overdue
                                ? 'Overdue, waiting $waitingLabel'
                                : 'Waiting $waitingLabel',
                            excludeSemantics: true,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (overdue) ...[
                                  Container(
                                    width: AppTheme.requestStatusDotSize,
                                    height: AppTheme.requestStatusDotSize,
                                    decoration: AppTheme.requestStatusDot(
                                      AppTheme.warning,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Text(
                                  waitingLabel!,
                                  style: AppTheme.requestMetadata,
                                ),
                              ],
                            ),
                          )
                        else
                          StatusIndicator(
                            status: status,
                            label: statusLabel(status),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    // One text run truncates only at the end of the metadata line.
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: reference,
                            style: AppTheme.requestMetadataReference,
                          ),
                          TextSpan(text: ' · $program · $studentType'),
                        ],
                      ),
                      style: AppTheme.requestMetadata,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        AppTheme.requestRowDivider,
      ],
    );
  }
}
