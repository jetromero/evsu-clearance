import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/staff_profile.dart';
import '../../core/config/supabase_provider.dart';
import '../../core/utils/app_error.dart';
import '../../student/domain/student_clearance.dart';

const pendingRequestPageSize = 25;

class StaffRequest {
  StaffRequest(this.data);
  final Map<String, dynamic> data;
  String get id => data['id'] as String;
  String get reference => data['reference_code'] as String;
  String get name => data['student_name'] as String;
  String get studentId => data['student_id'] as String;
  String get program => (data['programs'] as Map)['name'] as String;
  String get term => (data['academic_terms'] as Map)['name'] as String;
  String get submitted => displayDate(data['submitted_at'] as String);
  int get currentStep => data['current_step_order'] as int;
  String get kind => StudentKind.values
      .firstWhere(
        (kind) =>
            kind.type == data['student_type_code'] &&
            kind.category == data['undergraduate_category'],
      )
      .label;
  List<Map<String, dynamic>> get steps =>
      (data['clearance_approvals'] as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList()
        ..sort(
          (a, b) => (a['step_order'] as int).compareTo(b['step_order'] as int),
        );
  String get position =>
      steps.firstWhere(
            (step) => step['step_order'] == currentStep,
          )['position_name']
          as String;
}

abstract class StaffRepository {
  Future<List<StaffRequest>> listPending(int page);
  Future<StaffRequest?> loadPending(String id);

  /// Returns the resulting request status, including final Registrar review.
  Future<String> decide(
    String id,
    int step, {
    required bool approve,
    required String remarks,
  });
}

final staffRepositoryProvider = Provider<StaffRepository>(
  (ref) => SupabaseStaffRepository(ref.watch(supabaseClientProvider)),
);

// Position/department changes invalidate private data as well as account changes.
String? _staffAccess(AccessState state) {
  final profile = state.profile;
  if (state.status != AccessStatus.ready ||
      state.isRecovery ||
      profile == null ||
      profile.role != StaffRole.staff ||
      !profile.isActive ||
      profile.mustChangePassword ||
      profile.positionId == null) {
    return null;
  }
  return '${profile.id}:${profile.positionId}:${profile.departmentId}';
}

final pendingRequestsProvider = FutureProvider.autoDispose
    .family<List<StaffRequest>, int>((ref, page) {
      if (ref.watch(authControllerProvider.select(_staffAccess)) == null) {
        throw const AppException(
          'An active signatory position is required. Contact your Admin.',
        );
      }
      return ref.watch(staffRepositoryProvider).listPending(page);
    });

final staffRequestProvider = FutureProvider.autoDispose
    .family<StaffRequest?, String>((ref, id) {
      if (ref.watch(authControllerProvider.select(_staffAccess)) == null) {
        throw const AppException(
          'An active signatory position is required. Contact your Admin.',
        );
      }
      return ref.watch(staffRepositoryProvider).loadPending(id);
    });

class SupabaseStaffRepository implements StaffRepository {
  SupabaseStaffRepository(this.client);
  final SupabaseClient? client;
  SupabaseClient get _client =>
      client ?? (throw const AppException('Supabase is not configured.'));

  static const _columns =
      'id,reference_code,student_name,student_id,'
      'submitted_at,registrar_verified_at,student_type_code,undergraduate_category,current_step_order,'
      'programs(name),academic_terms(name),purpose_id,purpose_label,purpose_other_text,request_documents(document_type_id,label),'
      // Requests also link back to their current approval through
      // current_step_exists. Name the request_id relationship so Supabase
      // returns the whole sequence without an ambiguous-relationship error.
      'clearance_approvals!clearance_approvals_request_id_fkey'
      '(step_order,position_name,status,became_actionable_at,acted_at,remarks)';

  @override
  Future<List<StaffRequest>> listPending(int page) async {
    // RLS filters by the authenticated position, department, current pending
    // step, and earlier approvals. Filtering only in Flutter would expose data.
    final rows = await _client
        .from('clearance_requests')
        .select(_columns)
        .eq('status', 'in_progress')
        .order('submitted_at')
        .order('id')
        .range(
          page * pendingRequestPageSize,
          (page + 1) * pendingRequestPageSize - 1,
        );
    return rows.map(StaffRequest.new).toList();
  }

  @override
  Future<StaffRequest?> loadPending(String id) async {
    final row = await _client
        .from('clearance_requests')
        .select(_columns)
        .eq('id', id)
        .eq('status', 'in_progress')
        .maybeSingle();
    return row == null ? null : StaffRequest(row);
  }

  @override
  Future<String> decide(
    String id,
    int step, {
    required bool approve,
    required String remarks,
  }) async {
    final note = remarks.trim();
    if ((!approve && note.isEmpty) || note.length > 2000) {
      throw const AppException(
        'Enter remarks of up to 2000 characters. A reason is required to reject.',
      );
    }
    try {
      final result = await _client.rpc(
        'review_signatory_clearance_request',
        params: {
          'p_request_id': id,
          'p_step_order': step,
          'p_action': approve ? 'approve' : 'reject',
          'p_remarks': note.isEmpty ? null : note,
        },
      );
      final allowed = approve
          ? ['in_progress', 'awaiting_final_confirmation']
          : ['rejected'];
      if (result is! Map || !allowed.contains(result['status'])) {
        throw const AppException(
          'Decision could not be confirmed. Refresh before trying again.',
        );
      }
      return result['status'] as String;
    } on PostgrestException catch (error) {
      if (error.code == 'P0001') throw AppException(error.message);
      rethrow;
    }
  }
}
