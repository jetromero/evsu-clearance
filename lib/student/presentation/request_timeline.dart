import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/widgets/inline_message.dart';
import '../../core/widgets/section_card.dart';
import '../../core/widgets/status_chip.dart';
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
    return SectionCard(
      title: request.statusLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SelectableText(
            request.reference,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(request.program),
          Text(request.term),
          if (request.rejection != null)
            InlineMessage(
              'Reason for rejection: ${request.rejection}',
              isError: true,
            ),
          const SizedBox(height: 24),
          _TimelineItem(
            title: 'Request submitted',
            status: ClearanceStatus.approved,
            date: data['submitted_at'] as String?,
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
          if (request.history.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Request history'),
              children: [
                for (final event in request.history)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      _actionLabel(
                        event['action'] as String,
                        event['step_order'] as int?,
                      ),
                    ),
                    subtitle: Text(
                      [
                        displayDate(event['occurred_at'] as String?),
                        if (event['remarks'] != null)
                          event['remarks'] as String,
                      ].join('\n'),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  String _actionLabel(String action, int? order) {
    final label = switch (action) {
      'submitted' => 'Request submitted',
      'verified' => 'Registrar verified',
      'approved' => 'Approved',
      'rejected' => 'Rejected',
      'confirmed' => 'Registrar final confirmation',
      'resubmitted' => 'Request resubmitted',
      _ => 'Request updated',
    };
    return order == null ? label : '$label - step $order';
  }
}

class _TimelineItem extends StatelessWidget {
  const _TimelineItem({
    required this.title,
    required this.status,
    this.date,
    this.remarks,
    this.last = false,
  });
  final String title;
  final ClearanceStatus status;
  final String? date, remarks;
  final bool last;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 24,
          child: Column(
            children: [
              Icon(
                Icons.circle,
                size: 12,
                color: Theme.of(context).colorScheme.primary,
              ),
              if (!last)
                Expanded(
                  child: VerticalDivider(
                    thickness: 2,
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleSmall),
                StatusChip(status: status),
                if (date != null) Text(displayDate(date)),
                if (remarks != null && remarks!.isNotEmpty) Text(remarks!),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
