import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/status_badge.dart';
import '../domain/student_clearance.dart';

class RequestTimeline extends StatelessWidget {
  const RequestTimeline({super.key, required this.request});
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
    return AppCard(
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
          Row(
            children: [
              Expanded(
                child: SelectableText(
                  request.reference,
                  style: AppTheme.referenceCode,
                ),
              ),
              IconButton(
                tooltip: 'Copy reference code',
                icon: const Icon(Icons.copy_outlined),
                onPressed: () async {
                  HapticFeedback.lightImpact();
                  try {
                    await Clipboard.setData(
                      ClipboardData(text: request.reference),
                    );
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(const SnackBar(content: Text('Copied')));
                  } catch (_) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Could not copy. Please try again.'),
                      ),
                    );
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 24),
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
          for (final step in request.steps)
            _TimelineItem(
              title: step['position'] as String,
              status: stepStatus(step['status'] as String),
              date: step['acted_at'] as String?,
              remarks: step['remarks'] as String?,
            ),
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
          if (completed) ...[
            const SizedBox(height: 16),
            Text('Completion date: ${displayDate(request.completedAt)}'),
            const SizedBox(height: 12),
            Center(
              child: QrImageView(
                data: request.reference,
                size: 200,
                backgroundColor: Theme.of(context).colorScheme.surface,
                eyeStyle: QrEyeStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
                dataModuleStyle: QrDataModuleStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
                semanticsLabel: 'Completed clearance reference code',
              ),
            ),
            const Text(
              'QR contains your reference code.',
              textAlign: TextAlign.center,
            ),
          ],
          if (request.history.isNotEmpty) ...[
            const SizedBox(height: 12),
            _RequestHistory(request: request),
          ],
        ],
      ),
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
      'rejected' => '$role rejected',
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
