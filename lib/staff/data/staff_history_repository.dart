import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/staff_profile.dart';
import '../../core/config/supabase_provider.dart';
import '../../core/utils/app_error.dart';

const staffHistoryPageSize = 25;
typedef HistoryQuery = ({int page, String search, String? action});
const firstHistoryPage = (page: 0, search: '', action: null);

class StaffHistoryEntry {
  const StaffHistoryEntry(this.data);
  final Map<String, dynamic> data;
  String get id => data['id'] as String;
  String get name => data['student_name'] as String;
  String get program => data['program'] as String;
  String get reference => data['reference_code'] as String;
  String get action => data['action'] as String;
  String get date => data['occurred_at'] as String;
  String? get remarks => data['remarks'] as String?;
}

class StaffHistoryPage {
  const StaffHistoryPage({
    required this.entries,
    required this.totalCount,
    required this.doneToday,
  });
  final List<StaffHistoryEntry> entries;
  final int totalCount, doneToday;
}

abstract class StaffHistoryRepository {
  Future<StaffHistoryPage> load(HistoryQuery query);
}

final staffHistoryRepositoryProvider = Provider<StaffHistoryRepository>(
  (ref) => SupabaseStaffHistoryRepository(ref.watch(supabaseClientProvider)),
);

String? _historyAccess(AccessState state) {
  final profile = state.profile;
  return state.status == AccessStatus.ready &&
          !state.isRecovery &&
          profile?.role == StaffRole.staff &&
          profile!.isActive &&
          !profile.mustChangePassword
      ? profile.id
      : null;
}

final staffHistoryProvider = FutureProvider.autoDispose
    .family<StaffHistoryPage, HistoryQuery>((ref, query) {
      if (ref.watch(authControllerProvider.select(_historyAccess)) == null) {
        throw const AppException('Signatory access is required.');
      }
      return ref.watch(staffHistoryRepositoryProvider).load(query);
    }, retry: (_, _) => null);

final doneTodayProvider = FutureProvider.autoDispose<int>(
  (ref) async => (await ref.watch(
    staffHistoryProvider(firstHistoryPage).future,
  )).doneToday,
  retry: (_, _) => null,
);

class SupabaseStaffHistoryRepository implements StaffHistoryRepository {
  SupabaseStaffHistoryRepository(this.client);
  final SupabaseClient? client;

  @override
  Future<StaffHistoryPage> load(HistoryQuery query) async {
    if (client == null) throw const AppException('Supabase is not configured.');
    try {
      final result = await client!.rpc(
        'get_signatory_history',
        params: {
          'p_page': query.page,
          'p_search': query.search.trim(),
          'p_action': query.action,
        },
      );
      if (result is! Map ||
          result['items'] is! List ||
          result['total_count'] is! num ||
          result['done_today'] is! num) {
        throw const AppException('History could not be loaded. Please retry.');
      }
      return StaffHistoryPage(
        entries: (result['items'] as List)
            .map(
              (row) => StaffHistoryEntry(Map<String, dynamic>.from(row as Map)),
            )
            .toList(),
        totalCount: (result['total_count'] as num).toInt(),
        doneToday: (result['done_today'] as num).toInt(),
      );
    } on PostgrestException catch (error) {
      if (error.code == 'PGRST202' || error.code == '42883') {
        throw const AppException(
          'Signatory history is not set up yet. Ask your Admin to apply database migration 013, then retry.',
        );
      }
      if (error.code == 'P0001') throw AppException(error.message);
      rethrow;
    }
  }
}
