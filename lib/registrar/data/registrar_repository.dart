import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/staff_profile.dart';
import '../../core/config/supabase_provider.dart';
import '../../core/utils/app_error.dart';
import '../../student/domain/student_clearance.dart';

const registrarPageSize = 25;

class RegistrarRequest {
  RegistrarRequest(this.data);
  final Map<String, dynamic> data;
  String get id => data['id'] as String;
  String get reference => data['reference_code'] as String;
  String get name => data['student_name'] as String;
  String get studentId => data['student_id'] as String;
  String get birthdate => displayDate(data['birthdate'] as String);
  String get email => data['email'] as String;
  String get submitted => displayDate(data['submitted_at'] as String);
  String get program => (data['programs'] as Map)['name'] as String;
  String get term => (data['academic_terms'] as Map)['name'] as String;
  String get kind => StudentKind.values
      .firstWhere(
        (kind) =>
            kind.type == data['student_type_code'] &&
            kind.category == data['undergraduate_category'],
      )
      .label;
}

abstract class RegistrarRepository {
  Future<List<RegistrarRequest>> listSubmitted(int page);
  Future<RegistrarRequest?> loadSubmitted(String id);
  Future<void> verify(String id);
  Future<void> reject(String id, String reason);
}

final registrarRepositoryProvider = Provider<RegistrarRepository>(
  (ref) => SupabaseRegistrarRepository(ref.watch(supabaseClientProvider)),
);

// An account change also clears private request results, even while mounted.
String? _registrarId(AccessState state) =>
    state.status == AccessStatus.ready &&
        !state.isRecovery &&
        state.profile?.role == StaffRole.registrar &&
        state.profile!.isActive &&
        !state.profile!.mustChangePassword
    ? state.profile!.id
    : null;

final registrarQueueProvider = FutureProvider.autoDispose
    .family<List<RegistrarRequest>, int>((ref, page) {
      if (ref.watch(authControllerProvider.select(_registrarId)) == null) {
        throw const AppException('Registrar access is required.');
      }
      return ref.watch(registrarRepositoryProvider).listSubmitted(page);
    });

final registrarRequestProvider = FutureProvider.autoDispose
    .family<RegistrarRequest?, String>((ref, id) {
      if (ref.watch(authControllerProvider.select(_registrarId)) == null) {
        throw const AppException('Registrar access is required.');
      }
      return ref.watch(registrarRepositoryProvider).loadSubmitted(id);
    });

class SupabaseRegistrarRepository implements RegistrarRepository {
  SupabaseRegistrarRepository(this.client);
  final SupabaseClient? client;
  SupabaseClient get _client =>
      client ?? (throw const AppException('Supabase is not configured.'));

  // RLS independently requires an active authenticated staff account.
  static const _columns =
      'id,reference_code,student_name,student_id,birthdate,'
      'email,submitted_at,student_type_code,undergraduate_category,'
      'programs(name),academic_terms(name)';

  @override
  Future<List<RegistrarRequest>> listSubmitted(int page) async {
    final rows = await _client
        .from('clearance_requests')
        .select(_columns)
        .eq('status', 'submitted')
        .order('submitted_at')
        .order('id')
        .range(page * registrarPageSize, (page + 1) * registrarPageSize - 1);
    return rows.map(RegistrarRequest.new).toList();
  }

  @override
  Future<RegistrarRequest?> loadSubmitted(String id) async {
    final row = await _client
        .from('clearance_requests')
        .select(_columns)
        .eq('id', id)
        .eq('status', 'submitted')
        .maybeSingle();
    return row == null ? null : RegistrarRequest(row);
  }

  @override
  Future<void> verify(String id) => _act(id, 'verify');

  @override
  Future<void> reject(String id, String reason) {
    if (reason.trim().isEmpty || reason.trim().length > 2000) {
      throw const AppException('Enter a reason of up to 2000 characters.');
    }
    return _act(id, 'reject', reason.trim());
  }

  Future<void> _act(String id, String action, [String? reason]) async {
    try {
      // The RPC locks the request, checks the role, advances the configured
      // signatory snapshot, and records the decision in one transaction.
      final result = await _client.rpc(
        'review_submitted_clearance_request',
        params: {'p_request_id': id, 'p_action': action, 'p_remarks': reason},
      );
      final expected = action == 'verify' ? 'in_progress' : 'rejected';
      if (result is! Map || result['status'] != expected) {
        throw const AppException(
          'Decision could not be confirmed. Refresh the list before trying again.',
        );
      }
    } on PostgrestException catch (error) {
      if (error.code == 'P0001') throw AppException(error.message);
      rethrow;
    }
  }
}
