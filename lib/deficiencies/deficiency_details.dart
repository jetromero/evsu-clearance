import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import '../student/domain/student_clearance.dart';

/// Shared detail copy never includes staff identity or contact information.
class DeficiencyDetails extends StatelessWidget {
  const DeficiencyDetails({super.key, required this.data});
  final Map<String, dynamic> data;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        data['type_name'] as String? ?? data['type'] as String,
        style: AppTheme.timelineTitle,
      ),
      if (data['subject_code'] != null || data['subject_title'] != null)
        Text(
          [
            data['subject_code'],
            data['subject_title'],
          ].whereType<String>().join(' · '),
        ),
      if (data['term_received'] != null)
        Text('Term received: ${data['term_received']}'),
      if (data['deadline'] != null)
        Text('Deadline: ${displayDate(data['deadline'] as String)}'),
      if (data['description'] != null) Text(data['description'] as String),
      Text('Remarks: ${data['remarks']}'),
    ],
  );
}
