import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/staff_profile.dart';
import '../../core/config/supabase_provider.dart';
import '../../core/utils/app_error.dart';
import '../../core/utils/csv_export.dart';
import '../../student/data/request_choices.dart';
import '../../student/domain/student_clearance.dart';

class RequestListRow {
  const RequestListRow(this.data);
  final Map<String, dynamic> data;
  String get reference => data['reference_code'] as String;
  String get name => data['student_name'] as String;
  String get program => (data['programs'] as Map?)?['name'] as String? ?? '';
  // Release is a separate audited record; preserve the stored workflow status.
  String get displayStatus {
    final releases = data['releases'];
    final released = releases is Map
        ? releases['released_at'] != null
        : releases is List && releases.isNotEmpty;
    return data['status'] == 'completed' && released
        ? 'released'
        : data['status'] as String;
  }

  String get status => switch (displayStatus) {
    'submitted' => 'Awaiting Registrar verification',
    'in_progress' => 'In progress',
    'awaiting_final_confirmation' => 'Awaiting final confirmation',
    'completed' => 'Completed',
    'released' => 'Released',
    'rejected' => 'Rejected',
    'voided' => 'Voided',
    _ => 'Status unavailable',
  };
}

abstract class RequestListRepository {
  Future<List<RequestListRow>> page(String termId, int page);
}

final requestListRepositoryProvider = Provider<RequestListRepository>(
  (ref) => SupabaseRequestListRepository(ref.watch(supabaseClientProvider)),
);

const requestListPageSize = 100;

String requestListIdentity(AccessState state) {
  final profile = state.profile;
  if (state.status != AccessStatus.ready ||
      state.isRecovery ||
      profile == null ||
      !profile.isActive ||
      profile.mustChangePassword ||
      ![StaffRole.admin, StaffRole.registrar].contains(profile.role)) {
    throw const AppException('Admin or Registrar access is required.');
  }
  return profile.id;
}

final requestListProvider = FutureProvider.autoDispose
    .family<List<RequestListRow>, ({String termId, int page})>((ref, filter) {
      requestListIdentity(ref.watch(authControllerProvider));
      return ref
          .watch(requestListRepositoryProvider)
          .page(filter.termId, filter.page);
    });

class SupabaseRequestListRepository implements RequestListRepository {
  const SupabaseRequestListRepository(this.client);
  final SupabaseClient? client;

  @override
  Future<List<RequestListRow>> page(String termId, int page) async {
    final db = client;
    if (db == null) throw const AppException('Supabase is not configured.');
    // Existing RLS permits executives; anonymous users have no table access.
    final rows = await db
        .from('clearance_requests')
        .select(
          'id,reference_code,student_id,student_name,student_type_code,'
          'undergraduate_category,status,current_step_order,submitted_at,completed_at,programs(name),purpose_label,purpose_other_text,request_documents(label),releases(released_at)',
        )
        .eq('academic_term_id', termId)
        .order('submitted_at')
        .order('id')
        .range(
          page * requestListPageSize,
          (page + 1) * requestListPageSize - 1,
        );
    return rows.map(RequestListRow.new).toList();
  }
}

String requestsCsv(String term, List<RequestListRow> rows) => encodeCsv([
  [
    'Academic term',
    'Reference code',
    'Student ID',
    'Student name',
    'Program',
    'Student type',
    'Category',
    'Status',
    'Submitted',
    'Completed',
    'Documents requested',
    'Purpose',
  ],
  for (final row in rows)
    [
      term,
      row.reference,
      row.data['student_id'],
      row.name,
      row.program,
      row.data['student_type_code'],
      row.data['undergraduate_category'],
      row.status,
      displayDate(row.data['submitted_at'] as String?),
      displayDate(row.data['completed_at'] as String?),
      requestedDocuments(row.data),
      requestedPurpose(row.data),
    ],
]);
