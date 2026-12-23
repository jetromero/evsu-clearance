import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../../student/domain/student_clearance.dart';

class CommentRow extends StatelessWidget {
  const CommentRow({super.key, required this.data});
  final Map<String, dynamic> data;
  @override
  Widget build(BuildContext context) => Padding(
    padding: AppTheme.historyEntryPadding,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${data['office'] ?? 'Staff note'} · ${displayDate(data['created_at'] as String?)}',
          style: AppTheme.requestTerm,
        ),
        Text(data['body'] as String? ?? ''),
      ],
    ),
  );
}
