import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'design_widgets.dart';
import '../../student/domain/student_clearance.dart';

class ApproverLine extends StatelessWidget {
  const ApproverLine({super.key, required this.data});
  final Map<String, dynamic> data;
  @override
  Widget build(BuildContext context) {
    if (data['approver_name'] == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Approved by ${data['approver_name']}, ${data['approver_position'] ?? data['position'] ?? ''} - ${displayDate(data['acted_at'] as String?)}',
            style: AppTheme.requestTerm.copyWith(color: AppTheme.text),
          ),
          if (data['acted_for_name'] != null)
            BadgePill(label: 'Acting for ${data['acted_for_name']}'),
        ],
      ),
    );
  }
}
