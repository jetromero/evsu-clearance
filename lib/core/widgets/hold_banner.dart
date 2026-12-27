import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'design_widgets.dart';
import '../../student/domain/student_clearance.dart';

class HoldBanner extends StatelessWidget {
  const HoldBanner({super.key, required this.data, this.body});
  final Map<String, dynamic> data;
  final String? body;
  @override
  Widget build(BuildContext context) {
    final resolved = data['resolved_at'] != null;
    final due = DateTime.tryParse(data['due_at'] as String? ?? '');
    final days =
        data['days_left'] as int? ??
        (due == null ? null : due.difference(DateTime.now()).inSeconds / 86400)
            .ceilOrNull;
    return SummaryCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                resolved
                    ? Icons.check_circle_outline
                    : Icons.warning_amber_outlined,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  resolved ? 'Resolved' : 'Needs action',
                  style: AppTheme.timelineTitle,
                ),
              ),
            ],
          ),
          Text(
            data['type_name'] as String? ?? data['type'] as String? ?? 'Hold',
          ),
          if (body != null) Text(body!),
          if (data['subject_code'] != null)
            Text('${data['subject_code']} · ${data['subject_title']}'),
          if (data['term_received'] != null) Text('${data['term_received']}'),
          if (data['requires_proof'] == true) const Text('Proof required'),
          if (!resolved && days != null)
            Text(
              days < 0 ? '${-days} days overdue' : '$days days left',
              style: days < 0
                  ? AppTheme.messageText(context, isError: true)
                  : AppTheme.requestTerm,
            ),
          if (resolved)
            Text(
              'Resolved · ${displayDate(data['resolved_at'] as String)}',
              style: AppTheme.requestTerm,
            ),
          if (resolved && data['resolution_note'] != null)
            Text('${data['resolution_note']}'),
        ],
      ),
    );
  }
}

extension on num? {
  int? get ceilOrNull => this?.ceil();
}
