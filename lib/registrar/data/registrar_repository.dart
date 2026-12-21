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
  String get birthdate => displayDate(data['birthdate'] as String?);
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
  Future<RegistrarRequest?> loadSubmitted(
    String id, {
    String status = 'submitted',
    int? step,
  });
  Future<void> verify(String id);
  Future<void> reject(
    String id,
    String reason, {
    String status = 'submitted',
    int? step,
  });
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
    .family<RegistrarRequest?, ({String id, String status, int? step})>((
      ref,
      target,
    ) {
      if (ref.watch(authControllerProvider.select(_registrarId)) == null) {
        throw const AppException('Registrar access is required.');
      }
      if (![
        'submitted',
        'awaiting_final_confirmation',
      ].contains(target.status)) {
        return null;
      }
      return ref
          .watch(registrarRepositoryProvider)
          .loadSubmitted(target.id, status: target.status, step: target.step);
    });

class FinalConfirmationRequest extends RegistrarRequest {
  FinalConfirmationRequest(super.data);
  int get approvalCount => (data['approval_count'] as num).toInt();
  String get readyDate => displayDate(data['ready_at'] as String);
}

abstract class RegistrarFinalRepository {
  Future<List<FinalConfirmationRequest>> listReady(int page);

  /// Returns the completion timestamp saved by the database, not the phone.
  Future<String> confirm(String id);
}

final registrarFinalRepositoryProvider = Provider<RegistrarFinalRepository>(
  (ref) => SupabaseRegistrarFinalRepository(ref.watch(supabaseClientProvider)),
);

final registrarFinalQueueProvider = FutureProvider.autoDispose
    .family<List<FinalConfirmationRequest>, int>((ref, page) {
      if (ref.watch(authControllerProvider.select(_registrarId)) == null) {
        throw const AppException('Registrar access is required.');
      }
      return ref.watch(registrarFinalRepositoryProvider).listReady(page);
    });

class SupabaseRegistrarFinalRepository implements RegistrarFinalRepository {
  SupabaseRegistrarFinalRepository(this.client);
  final SupabaseClient? client;
  SupabaseClient get _client =>
      client ?? (throw const AppException('Supabase is not configured.'));

  @override
  Future<List<FinalConfirmationRequest>> listReady(int page) async {
    try {
      // The server checks every saved approval before returning a request.
      // No ambiguous embedded relationships or client-side eligibility filters.
      final result = await _client.rpc(
        'list_registrar_final_requests',
        params: {'p_page': page},
      );
      if (result is! List) {
        throw const AppException(
          'Final confirmation requests could not be loaded. Please retry.',
        );
      }
      return result
          .map(
            (row) =>
                FinalConfirmationRequest(Map<String, dynamic>.from(row as Map)),
          )
          .toList();
    } on PostgrestException catch (error) {
      throw _finalReviewError(error);
    }
  }

  @override
  Future<String> confirm(String id) async {
    try {
      final result = await _client.rpc(
        'confirm_clearance_completion',
        params: {'p_request_id': id},
      );
      if (result is! Map ||
          result['status'] != 'completed' ||
          result['completed_at'] is! String ||
          DateTime.tryParse(result['completed_at'] as String) == null) {
        throw const AppException(
          'Completion could not be confirmed. Refresh the list before trying again.',
        );
      }
      return result['completed_at'] as String;
    } on PostgrestException catch (error) {
      throw _finalReviewError(error);
    }
  }

  Object _finalReviewError(PostgrestException error) {
    if (error.code == 'P0001') return AppException(error.message);
    if (error.code == 'PGRST202' || error.code == '42883') {
      return const AppException(
        'Final confirmation is not set up yet. Ask your Admin to apply database migration 007, then retry.',
      );
    }
    return error;
  }
}

class SupabaseRegistrarRepository implements RegistrarRepository {
  SupabaseRegistrarRepository(this.client);
  final SupabaseClient? client;
  SupabaseClient get _client =>
      client ?? (throw const AppException('Supabase is not configured.'));

  @override
  Future<List<RegistrarRequest>> listSubmitted(int page) async {
    // Only the Registrar can retrieve birthdates/contact details for review.
    // Direct table queries cannot expose those columns to signatories.
    final rows = await _client.rpc(
      'list_registrar_verification_requests',
      params: {'p_page': page},
    );
    if (rows is! List) {
      throw const AppException(
        'Verification requests could not be loaded. Please retry.',
      );
    }
    return rows
        .map((row) => RegistrarRequest(Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  @override
  Future<RegistrarRequest?> loadSubmitted(
    String id, {
    String status = 'submitted',
    int? step,
  }) async {
    if (!['submitted', 'awaiting_final_confirmation'].contains(status)) {
      return null;
    }
    final row = await _client.rpc(
      'get_registrar_review_request',
      params: {
        'p_request_id': id,
        'p_expected_status': status,
        'p_expected_step': step,
      },
    );
    return row == null
        ? null
        : RegistrarRequest(Map<String, dynamic>.from(row as Map));
  }

  @override
  Future<void> verify(String id) => _act(id, 'verify');

  @override
  Future<void> reject(
    String id,
    String reason, {
    String status = 'submitted',
    int? step,
  }) async {
    if (!['submitted', 'awaiting_final_confirmation'].contains(status)) {
      throw const AppException(
        'The Registrar can reject only requests awaiting verification or final confirmation.',
      );
    }
    if (reason.trim().isEmpty || reason.trim().length > 2000) {
      throw const AppException('Enter a reason of up to 2000 characters.');
    }
    try {
      final result = await _client.rpc(
        'reject_reviewed_clearance_request',
        params: {
          'p_request_id': id,
          'p_expected_status': status,
          'p_expected_step': step,
          'p_remarks': reason.trim(),
        },
      );
      if (result is! Map || result['status'] != 'rejected') {
        throw const AppException(
          'Rejection could not be confirmed. Refresh the list before trying again.',
        );
      }
    } on PostgrestException catch (error) {
      if (error.code == 'P0001') throw AppException(error.message);
      rethrow;
    }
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
