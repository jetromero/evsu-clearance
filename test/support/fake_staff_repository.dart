import 'dart:async';

import 'package:evsu_clearance/core/utils/app_error.dart';
import 'package:evsu_clearance/staff/data/staff_repository.dart';

class FakeStaffRepository implements StaffRepository {
  final request = StaffRequest({
    'id': 'request-1',
    'reference_code': 'EVSU-ABC23456',
    'student_name': 'Test Student',
    'student_id': '2026-001',
    'submitted_at': '2026-10-28T02:00:00Z',
    'current_step_order': 2,
    'student_type_code': 'alumni',
    'undergraduate_category': null,
    'programs': {'name': 'Test Program'},
    'academic_terms': {'name': 'Test Term'},
    'clearance_approvals': [
      {
        'step_order': 1,
        'position_name': 'First office',
        'status': 'approved',
        'acted_at': '2026-10-29',
      },
      {
        'step_order': 2,
        'position_name': 'Accountant Designate',
        'status': 'pending',
      },
      {
        'step_order': 3,
        'position_name': 'Last office',
        'status': 'not_reached',
      },
    ],
  });
  bool pending = true, fail = false, failLoad = false;
  bool loseResponse = false;
  String outcome = 'in_progress';
  int decisions = 0, loads = 0, lists = 0;
  int? step;
  bool? approved;
  String? remarks;
  Completer<void>? decision;

  @override
  Future<List<StaffRequest>> listPending(int page) async {
    lists++;
    if (failLoad) throw const AppException('Could not load requests.');
    return pending && page == 0 ? [request] : [];
  }

  @override
  Future<StaffRequest?> loadPending(String id) async {
    loads++;
    return pending ? request : null;
  }

  @override
  Future<String> decide(
    String id,
    int step, {
    required bool approve,
    required String remarks,
  }) async {
    decisions++;
    this.step = step;
    approved = approve;
    this.remarks = remarks.trim();
    if (decision != null) await decision!.future;
    if (loseResponse) pending = false;
    if (fail || loseResponse) {
      throw const AppException('Connection lost. Refresh before retrying.');
    }
    pending = false;
    return approve ? outcome : 'rejected';
  }
}
