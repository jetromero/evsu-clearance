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
  });
  final String name, reference, program, studentType, status;
  final VoidCallback onTap;

  static String statusLabel(String status) => switch (status) {
    'submitted' => 'To verify',
    'in_progress' => 'In progress',
    'awaiting_final_confirmation' => 'To confirm',
    'completed' => 'Completed',
    'rejected' => 'Rejected',
    _ => 'Unavailable',
  };
  static ClearanceStatus statusVisual(String status) => switch (status) {
    'completed' => ClearanceStatus.approved,
    'rejected' => ClearanceStatus.rejected,
    _ => ClearanceStatus.pending,
  };

  @override
  Widget build(BuildContext context) {
    final color = AppTheme.requestStatusColor(context, status);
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
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: AppTheme.requestStatusDotSize,
                              height: AppTheme.requestStatusDotSize,
                              decoration: AppTheme.requestStatusDot(color),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              statusLabel(status),
                              style: AppTheme.requestStatusText(color),
                            ),
                          ],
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
