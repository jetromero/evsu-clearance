import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/supabase_provider.dart';
import '../utils/app_error.dart';

abstract class ApprovalRepository {
  Future<bool> pinRequired(String request, String action);
  Future<void> sendPin(String request, String action);
  Future<Map<String, dynamic>> act(String rpc, Map<String, dynamic> params);
}

final approvalRepositoryProvider = Provider<ApprovalRepository>(
  (ref) => SupabaseApprovalRepository(ref.watch(supabaseClientProvider)),
);

class SupabaseApprovalRepository implements ApprovalRepository {
  const SupabaseApprovalRepository(this.client);
  final SupabaseClient? client;
  SupabaseClient get _db =>
      client ?? (throw const AppException('Service unavailable.'));

  @override
  Future<bool> pinRequired(String request, String action) async {
    final result = await _db.rpc(
      'approval_pin_required',
      params: {'p_request_id': request, 'p_action': action},
    );
    // Only an explicit false from the authorized server can skip the PIN form.
    return result != false;
  }

  @override
  Future<void> sendPin(String request, String action) async {
    final response = await _db.functions.invoke(
      'request-approval-pin',
      body: {'request_id': request, 'action': action},
    );
    if (response.status != 200 ||
        response.data is! Map ||
        response.data['sent'] != true) {
      throw const AppException("We couldn't send the PIN. Try again.");
    }
  }

  @override
  Future<Map<String, dynamic>> act(
    String rpc,
    Map<String, dynamic> params,
  ) async =>
      Map<String, dynamic>.from(await _db.rpc(rpc, params: params) as Map);
}
