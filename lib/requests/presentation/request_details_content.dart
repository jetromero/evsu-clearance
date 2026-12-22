import 'package:flutter/material.dart';
import '../../student/data/request_choices.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/design_widgets.dart';
import '../../core/widgets/reference_code_row.dart';
import '../../core/widgets/section_header.dart';
import '../../student/domain/student_clearance.dart';
import '../../student/presentation/request_timeline.dart';
import '../data/request_list_repository.dart';
import 'request_list_data.dart';
import 'attachments_section.dart';

/// Shared by executive and signatory detail screens. Private fields are rendered
/// only when supplied by the role-guarded backend; never fetched for signatories.
class RequestDetailsContent extends StatelessWidget {
  const RequestDetailsContent({super.key, required this.data});
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final row = RequestListRow(data);
    final status = data['status'] as String;
    final steps = (data['clearance_approvals'] as List? ?? const [])
        .map(
          (step) => <String, dynamic>{
            ...Map<String, dynamic>.from(step as Map),
            'position': step['position_name'],
          },
        )
        .toList();
    final timeline = StudentRequest({
      ...data,
      'request_id': data['id'],
      'program': row.program,
      'academic_term': (data['academic_terms'] as Map?)?['name'] ?? '',
      'steps': steps,
      'history': <Map<String, dynamic>>[],
    });
    final fields = <String, String>{
      'Documents requested': requestedDocuments(data).isEmpty
          ? 'Not recorded'
          : requestedDocuments(data),
      'Purpose': requestedPurpose(data).isEmpty
          ? 'Not recorded'
          : requestedPurpose(data),
      'Student ID': data['student_id'] as String? ?? '',
      if (data['email'] != null) 'Email': data['email'] as String,
      'Student type': row.studentTypeLabel,
      'Term': (data['academic_terms'] as Map?)?['name'] as String? ?? '',
      'Submitted': displayDate(data['submitted_at'] as String?),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title: row.name, compact: true),
        const SizedBox(height: 6),
        Text(row.program, style: AppTheme.requestProgram),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: StatusIndicator(
            status: status,
            label: switch (status) {
              'submitted' => 'To verify',
              'awaiting_final_confirmation' => 'To confirm',
              _ => row.status,
            },
          ),
        ),
        const SizedBox(height: 12),
        ReferenceCodeRow(code: row.reference),
        const SizedBox(height: 24),
        const SectionHeader(title: 'Details', compact: true),
        const SizedBox(height: 8),
        for (final entry in fields.entries) ...[
          Padding(
            padding: AppTheme.historyEntryPadding,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(entry.key, style: AppTheme.requestProgram),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 2,
                  child: Text(entry.value, textAlign: TextAlign.end),
                ),
              ],
            ),
          ),
          if (entry.key != fields.keys.last) AppTheme.historyDivider,
        ],
        if (status == 'rejected') ...[
          const SizedBox(height: 24),
          Container(
            padding: AppTheme.remarksPadding,
            decoration: AppTheme.remarksDecoration,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Rejected by ${data['rejecting_office'] ?? 'Office unavailable'}',
                  style: AppTheme.timelineTitle,
                ),
                const SizedBox(height: 8),
                Text(
                  data['rejection_remarks'] as String? ?? '',
                  style: AppTheme.requestProgram,
                ),
                const SizedBox(height: 8),
                Text(
                  displayDate(data['rejected_at'] as String?),
                  style: AppTheme.requestTerm,
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 24),
        const SectionHeader(title: 'Progress', compact: true),
        const SizedBox(height: 16),
        StatusTimeline(request: timeline, stepsOnly: true),
        const SizedBox(height: 24),
        AttachmentsSection(
          key: ValueKey(data['id']),
          requestId: data['id'] as String,
        ),
      ],
    );
  }
}
