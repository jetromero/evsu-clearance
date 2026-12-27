import 'package:evsu_clearance/core/data/approval_repository.dart';
import 'package:evsu_clearance/registrar/data/registrar_repository.dart';
import 'package:evsu_clearance/staff/data/staff_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Existing queue/error tests use the explicit PIN-disabled configuration.
/// PIN-enabled dialogs and server checks have separate tests; no production
/// authorization path is bypassed or altered by this test adapter.
class WorkflowApprovals implements ApprovalRepository {
  WorkflowApprovals(this.ref, {this.requiresPin = false});
  final Ref ref;
  final bool requiresPin;
  @override
  Future<bool> pinRequired(String request, String action) async => requiresPin;
  @override
  Future<void> sendPin(String request, String action) async {}
  @override
  Future<Map<String, dynamic>> act(String rpc, Map<String, dynamic> p) async {
    if (requiresPin && p['p_pin'] != '123456') {
      return {'error': 'Invalid or expired PIN.'};
    }
    final id = p['p_request_id'] as String;
    switch (rpc) {
      case 'review_submitted_clearance_request':
        await ref.read(registrarRepositoryProvider).verify(id);
        return {'status': 'in_progress'};
      case 'confirm_clearance_completion':
        final at = await ref.read(registrarFinalRepositoryProvider).confirm(id);
        return {'status': 'completed', 'completed_at': at};
      case 'review_signatory_clearance_request':
        final status = await ref
            .read(staffRepositoryProvider)
            .decide(
              id,
              p['p_step_order'] as int,
              approve: true,
              remarks: p['p_remarks'] as String? ?? '',
            );
        return {'status': status};
      default:
        throw StateError('Unexpected workflow RPC: $rpc');
    }
  }
}
