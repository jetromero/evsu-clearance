import '../../core/widgets/approver_line.dart';
import '../../deficiencies/deficiency_details.dart';
import '../../core/widgets/design_widgets.dart';
import 'package:flutter/material.dart';
import '../../student/data/request_choices.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/reference_code_row.dart';
import '../../core/widgets/status_badge.dart';
import '../domain/student_clearance.dart';

class RequestTimeline extends StatelessWidget {
  const RequestTimeline({
    super.key,
    required this.request,
    this.onResubmit,
    this.stepsOnly = false,
  });
  final bool stepsOnly;
  final VoidCallback? onResubmit;
  final StudentRequest request;

  @override
  Widget build(BuildContext context) {
    final data = request.data;
    final verified = data['registrar_verified_at'] != null;
    final completed = request.status == 'completed';
    final verificationRejected =
        request.status == 'rejected' &&
        data['rejection_stage'] == 'verification';
    final finalRejected =
        request.status == 'rejected' &&
        data['rejection_stage'] == 'final_confirmation';
    final progress = <Widget>[
      _TimelineItem(
        title: 'Request submitted',
        status: ClearanceStatus.approved,
        date: data['submitted_at'] as String?,
        submitted: true,
      ),
      _TimelineItem(
        title: 'Registrar verification',
        status: verificationRejected
            ? ClearanceStatus.rejected
            : verified
            ? ClearanceStatus.approved
            : ClearanceStatus.pending,
        date: data['registrar_verified_at'] as String?,
        remarks: verificationRejected ? request.rejection : null,
      ),
      for (final step in request.steps) ...[
        _TimelineItem(
          title: step['position'] as String,
          status: stepStatus(step['status'] as String),
          date: step['acted_at'] as String?,
          remarks: step['remarks'] as String?,
        ),
        if (step['status'] == 'approved' &&
            (stepsOnly || data['show_approver_names_to_students'] != false))
          ApproverLine(data: step),
      ],
      _TimelineItem(
        title: 'Registrar final confirmation',
        status: completed
            ? ClearanceStatus.approved
            : finalRejected
            ? ClearanceStatus.rejected
            : request.status == 'awaiting_final_confirmation'
            ? ClearanceStatus.pending
            : ClearanceStatus.notReached,
        date: request.completedAt,
        remarks: finalRejected ? request.rejection : null,
      ),
      _TimelineItem(
        title: 'Completed',
        last: true,
        status: completed
            ? ClearanceStatus.approved
            : ClearanceStatus.notReached,
        date: request.completedAt,
      ),
    ];
    if (stepsOnly) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: progress,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (completed) ...[
          DarkCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Clearance completed', style: AppTheme.darkTitle),
                const SizedBox(height: 12),
                ReferenceCodeRow(code: request.reference, dark: true),
                const SizedBox(height: 8),
                Text(
                  'Completion date: ${displayDate(request.completedAt)}',
                  style: AppTheme.darkCaption,
                ),
                const SizedBox(height: 16),
                Center(
                  child: ClipRRect(
                    borderRadius: AppTheme.qrRadius,
                    child: QrImageView(
                      data: request.reference,
                      size: AppTheme.referenceQrSize,
                      padding: AppTheme.referenceQrPadding,
                      backgroundColor: AppTheme.canvas,
                      eyeStyle: const QrEyeStyle(color: AppTheme.text),
                      dataModuleStyle: const QrDataModuleStyle(
                        color: AppTheme.text,
                      ),
                      semanticsLabel:
                          'Completed clearance reference code: ${request.reference}',
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'QR contains your reference code.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (data['holds'] == null &&
            (data['open_deficiencies'] as List? ?? []).isNotEmpty) ...[
          SummaryCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Needs attention',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                for (final item in data['open_deficiencies'] as List) ...[
                  const SizedBox(height: 12),
                  DeficiencyDetails(
                    data: Map<String, dynamic>.from(item as Map),
                  ),
                ],
                const SizedBox(height: 12),
                const Text(
                  'Contact the office responsible for each requirement to complete it. Then check here again for updates.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                request.statusLabel,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(request.program, style: AppTheme.requestProgram),
              const SizedBox(height: 2),
              Text(request.term, style: AppTheme.requestTerm),
              const SizedBox(height: 12),
              if (!completed) ReferenceCodeRow(code: request.reference),
              const SizedBox(height: 24),
              Text(
                'Documents requested: ${requestedDocuments(request.data).isEmpty ? 'Not recorded' : requestedDocuments(request.data)}',
              ),
              Text(
                'Purpose: ${requestedPurpose(request.data).isEmpty ? 'Not recorded' : requestedPurpose(request.data)}',
              ),
              const SizedBox(height: 12),
              ...progress,
              if (request.status == 'rejected' && onResubmit != null) ...[
                const Text(
                  'Correct your details and resubmit to the step that rejected your request. Earlier approvals are kept.',
                ),
                const SizedBox(height: 12),
                PrimaryButton(
                  label: 'Correct and resubmit',
                  icon: Icons.edit_outlined,
                  onPressed: onResubmit,
                ),
                const SizedBox(height: 24),
              ],
              if (request.history.isNotEmpty) ...[
                const SizedBox(height: 12),
                _RequestHistory(request: request),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _TimelineItem extends StatelessWidget {
  const _TimelineItem({
    required this.title,
    required this.status,
    this.date,
    this.remarks,
    this.last = false,
    this.submitted = false,
  });
  final String title;
  final ClearanceStatus status;
  final String? date, remarks;
  final bool last, submitted;

  String get detail {
    final formatted = displayDate(date);
    if (submitted) return formatted;
    final label = switch (status) {
      ClearanceStatus.approved => 'Approved',
      ClearanceStatus.pending => 'Pending',
      ClearanceStatus.rejected => 'Rejected',
      ClearanceStatus.notReached => 'Not yet reached',
    };
    return formatted.isNotEmpty &&
            (status == ClearanceStatus.approved ||
                status == ClearanceStatus.rejected)
        ? '$label \u00b7 $formatted'
        : label;
  }

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: AppTheme.timelineIconSize,
          child: Column(
            children: [
              Icon(
                status == ClearanceStatus.notReached
                    ? Icons.radio_button_unchecked
                    : status.icon,
                size: AppTheme.timelineIconSize,
                color: status.color(context),
              ),
              if (!last)
                Expanded(
                  child: VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  title,
                  style: AppTheme.timelineStepTitle(
                    unreached: status == ClearanceStatus.notReached,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: AppTheme.timelineDetail(status.color(context)),
                ),
                if (remarks?.isNotEmpty ?? false) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: AppTheme.remarksPadding,
                    decoration: AppTheme.remarksDecoration,
                    child: Text(remarks!, style: AppTheme.requestProgram),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// A plain header avoids ListTile's global tonal row decoration.
class _RequestHistory extends StatefulWidget {
  const _RequestHistory({required this.request});
  final StudentRequest request;
  @override
  State<_RequestHistory> createState() => _RequestHistoryState();
}

class _RequestHistoryState extends State<_RequestHistory> {
  bool _expanded = false;

  String _actionLabel(Map<String, dynamic> event) {
    final order = event['step_order'] as int?;
    String role = 'Registrar';
    if (order != null) {
      final steps = widget.request.steps.where(
        (step) => step['step_order'] == order,
      );
      role = steps.isEmpty
          ? 'Signatory (step $order)'
          : steps.first['position'] as String;
    }
    return switch (event['action']) {
      'submitted' => 'Request submitted',
      'verified' => 'Registrar verified',
      'approved' => '$role approved',
      'rejected' =>
        event['actor_role'] == 'registrar'
            ? 'Registrar rejected'
            : '$role rejected',
      'confirmed' => 'Registrar final confirmation',
      'resubmitted' => 'Request resubmitted',
      _ => 'Request updated',
    };
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        button: true,
        expanded: _expanded,
        child: InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                Expanded(child: Text('History', style: AppTheme.timelineTitle)),
                AnimatedRotation(
                  turns: _expanded ? 0.5 : 0,
                  duration: AppTheme.motion,
                  child: const Icon(Icons.expand_more),
                ),
              ],
            ),
          ),
        ),
      ),
      if (_expanded)
        for (final event in widget.request.history) ...[
          AppTheme.historyDivider,
          Padding(
            padding: AppTheme.historyEntryPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _actionLabel(event),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                Text(
                  displayDate(event['occurred_at'] as String?),
                  style: AppTheme.requestTerm,
                ),
                if (event['remarks'] != null)
                  Text(
                    event['remarks'] as String,
                    style: AppTheme.requestProgram,
                  ),
              ],
            ),
          ),
        ],
    ],
  );
}

typedef StatusTimeline = RequestTimeline;
