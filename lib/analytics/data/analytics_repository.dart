import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/staff_profile.dart';
import '../../core/config/supabase_provider.dart';
import '../../core/utils/app_error.dart';

typedef AnalyticsRow = Map<String, dynamic>;

// A small display threshold avoids presenting charts from one or two requests.
// Counts and CSV remain available to authorized executives.
const minimumAnalyticsRequests = 3;

class AnalyticsData {
  const AnalyticsData({
    required this.programs,
    required this.reasons,
    required this.destinations,
  });
  final List<AnalyticsRow> programs, reasons, destinations;
  int get requestCount => programs.fold(
    0,
    (total, row) =>
        total +
        (row['shiftees'] as num).toInt() +
        (row['transferees'] as num).toInt(),
  );
}

abstract class AnalyticsRepository {
  Future<List<AnalyticsRow>> terms();
  Future<AnalyticsData> load(String termId);
}

final analyticsRepositoryProvider = Provider<AnalyticsRepository>(
  (ref) => SupabaseAnalyticsRepository(ref.watch(supabaseClientProvider)),
);

// Watching the identity clears these private results on logout/account changes.
String? _executiveId(AccessState state) {
  final profile = state.profile;
  return state.status == AccessStatus.ready &&
          !state.isRecovery &&
          profile != null &&
          profile.isActive &&
          !profile.mustChangePassword &&
          (profile.role == StaffRole.admin ||
              profile.role == StaffRole.registrar)
      ? profile.id
      : null;
}

void _requireAccess(Ref ref) {
  if (ref.watch(authControllerProvider.select(_executiveId)) == null) {
    throw const AppException('Admin or Registrar access is required.');
  }
}

final analyticsTermsProvider = FutureProvider.autoDispose<List<AnalyticsRow>>((
  ref,
) {
  _requireAccess(ref);
  return ref.watch(analyticsRepositoryProvider).terms();
});

final analyticsDataProvider = FutureProvider.autoDispose
    .family<AnalyticsData, String>((ref, termId) {
      _requireAccess(ref);
      return ref.watch(analyticsRepositoryProvider).load(termId);
    });

class SupabaseAnalyticsRepository implements AnalyticsRepository {
  SupabaseAnalyticsRepository(this.client);
  final SupabaseClient? client;

  // Page through aggregates so Supabase's row limit never silently cuts totals.
  Future<List<AnalyticsRow>> _read(
    String view,
    List<String> order, {
    String? termId,
    bool ascending = true,
  }) async {
    final db = client;
    if (db == null) {
      throw const AppException('Connect Supabase to load analytics.');
    }
    final rows = <AnalyticsRow>[];
    const size = 500;
    for (var offset = 0; ; offset += size) {
      var query = db.from(view).select();
      if (termId != null) query = query.eq('academic_term_id', termId);
      var sorted = query.order(order.first, ascending: ascending);
      for (final column in order.skip(1)) {
        sorted = sorted.order(column, ascending: ascending);
      }
      final page = await sorted.range(offset, offset + size - 1);
      rows.addAll(page);
      if (page.length < size) return rows;
    }
  }

  @override
  Future<List<AnalyticsRow>> terms() => _read('analytics_terms', [
    'starts_on',
    'academic_term_id',
  ], ascending: false);

  @override
  Future<AnalyticsData> load(String termId) async {
    final results = await Future.wait([
      _read('analytics_program_counts', [
        'program_code',
        'program_id',
      ], termId: termId),
      _read(
        'analytics_reasons',
        ['request_count', 'reason_id'],
        termId: termId,
        ascending: false,
      ),
      _read('analytics_destinations', [
        'source_code',
        'source_program_id',
        'destination_program_id',
      ], termId: termId),
    ]);
    return AnalyticsData(
      programs: results[0],
      reasons: results[1],
      destinations: results[2],
    );
  }
}
