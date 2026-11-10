import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../registrar/data/registrar_repository.dart';
import '../data/request_list_repository.dart';
import '../../core/config/supabase_provider.dart';
import '../../student/domain/student_clearance.dart';

enum RequestListKind { all, verify, confirm }

// Display-only lookup. Request RPCs, permissions and decisions stay unchanged.
// Include inactive programs so historical requests keep their official code.
final requestProgramCodesProvider =
    FutureProvider.autoDispose<Map<String, String>>((ref) async {
      final client = ref.watch(supabaseClientProvider);
      if (client == null) return {};
      final rows = await client.from('programs').select('name,code');
      return {
        for (final row in rows) row['name'] as String: row['code'] as String,
      };
    });

extension RequestListDisplay on RequestListRow {
  StudentKind? get studentKind => StudentKind.values
      .where(
        (kind) =>
            kind.type == data['student_type_code'] &&
            kind.category == data['undergraduate_category'],
      )
      .firstOrNull;
  String get studentTypeLabel => studentKind == StudentKind.returnee
      ? 'Returnee'
      : studentKind?.label ?? 'Unknown type';
  String programCode(Map<String, String> codes) =>
      (data['programs'] as Map?)?['code'] as String? ?? codes[program] ?? '—';
}

// Compose the existing guarded page providers without changing backend queries.
// Filtering must cover every page, including when the match is on a later page.
final executiveRequestsProvider = FutureProvider.autoDispose
    .family<List<RequestListRow>, ({RequestListKind kind, String termId})>((
      ref,
      filter,
    ) async {
      final result = <RequestListRow>[];
      for (var page = 0; ; page++) {
        final List<RequestListRow> rows;
        if (filter.kind == RequestListKind.all) {
          rows = await ref.watch(
            requestListProvider((termId: filter.termId, page: page)).future,
          );
        } else {
          final List<RegistrarRequest> queue =
              filter.kind == RequestListKind.verify
              ? await ref.watch(registrarQueueProvider(page).future)
              : await ref.watch(registrarFinalQueueProvider(page).future);
          rows = [
            for (final request in queue)
              RequestListRow({
                ...request.data,
                'status': filter.kind == RequestListKind.verify
                    ? 'submitted'
                    : 'awaiting_final_confirmation',
              }),
          ];
        }
        if (!ref.mounted) return result;
        result.addAll(rows);
        if (rows.length <
            (filter.kind == RequestListKind.all
                ? requestListPageSize
                : registrarPageSize)) {
          return result;
        }
      }
    });
