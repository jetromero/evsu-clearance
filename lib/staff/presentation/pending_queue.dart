import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../student/domain/student_clearance.dart';
import '../data/staff_repository.dart';

// Reuse existing guarded reads. Search, totals and filters cover every page.
final pendingQueueProvider = FutureProvider.autoDispose<List<StaffRequest>>((
  ref,
) async {
  final requests = <StaffRequest>[];
  for (var page = 0; ; page++) {
    final batch = await ref.watch(pendingRequestsProvider(page).future);
    if (!ref.mounted) return [];
    requests.addAll(batch);
    if (batch.length < pendingRequestPageSize) {
      requests.sort((a, b) {
        final date = (submittedAt(a) ?? DateTime.utc(9999)).compareTo(
          submittedAt(b) ?? DateTime.utc(9999),
        );
        return date != 0
            ? date
            : '${a.data['id'] ?? ''}'.compareTo('${b.data['id'] ?? ''}');
      });
      return requests;
    }
  }
});

// School-selected limit: five calendar days (weekends included) at this step.
final overdueAfterProvider = Provider<Duration?>(
  (ref) => const Duration(days: 5),
);
final queueNowProvider = Provider<DateTime>((ref) => DateTime.now());

DateTime? submittedAt(StaffRequest request) =>
    DateTime.tryParse('${request.data['submitted_at'] ?? ''}');

Duration? waitingTime(StaffRequest request, DateTime now) {
  final steps = request.data['clearance_approvals'] as List? ?? [];
  final current = steps
      .cast<Map>()
      .where((step) => step['step_order'] == request.data['current_step_order'])
      .firstOrNull;
  final actionable = DateTime.tryParse(
    '${current?['became_actionable_at'] ?? ''}',
  );
  if (actionable == null) return null;
  final elapsed = now.difference(actionable);
  return elapsed.isNegative ? Duration.zero : elapsed;
}

bool isOverdue(StaffRequest request, DateTime now, Duration? limit) {
  final elapsed = waitingTime(request, now);
  return limit != null && elapsed != null && elapsed >= limit;
}

String waitingLabel(StaffRequest request, DateTime now) {
  final elapsed = waitingTime(request, now);
  if (elapsed == null) return 'Waiting time unavailable';
  if (elapsed.inDays > 0) return 'Waiting ${elapsed.inDays}d';
  if (elapsed.inHours > 0) return 'Waiting ${elapsed.inHours}h';
  if (elapsed.inMinutes > 0) return 'Waiting ${elapsed.inMinutes}m';
  return 'Just reached your step';
}

StudentKind? requestKind(StaffRequest request) => StudentKind.values
    .where(
      (kind) =>
          kind.type == request.data['student_type_code'] &&
          kind.category == request.data['undergraduate_category'],
    )
    .firstOrNull;

enum PendingFilter {
  all,
  overdue,
  graduating,
  graduated,
  shiftee,
  transferee,
  returnee,
}

List<StaffRequest> filterPending(
  List<StaffRequest> requests,
  String search,
  PendingFilter filter,
  DateTime now,
  Duration? limit,
) {
  final query = search.trim().toLowerCase();
  return requests.where((request) {
    final kind = requestKind(request);
    final matches = switch (filter) {
      PendingFilter.all => true,
      PendingFilter.overdue => isOverdue(request, now, limit),
      PendingFilter.graduating => kind == StudentKind.graduating,
      PendingFilter.graduated => kind == StudentKind.graduated,
      PendingFilter.shiftee => kind == StudentKind.shiftee,
      PendingFilter.transferee => kind == StudentKind.transferee,
      PendingFilter.returnee => kind == StudentKind.returnee,
    };
    return matches &&
        [
          request.name,
          request.studentId,
          request.program,
          kind?.label ?? '',
        ].join(' ').toLowerCase().contains(query);
  }).toList();
}
