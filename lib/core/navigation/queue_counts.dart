import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../registrar/data/registrar_repository.dart';
import '../../staff/data/staff_repository.dart';

// Reuse the guarded queue providers and their existing server calls. Watching
// each page also updates the badge after an action or pull-to-refresh.
Future<int> _countPages<T>(
  Ref ref,
  int pageSize,
  Future<List<T>> Function(int page) load,
) async {
  var count = 0;
  for (var page = 0; ; page++) {
    final rows = await load(page);
    if (!ref.mounted) return count;
    count += rows.length;
    if (rows.length < pageSize) return count;
  }
}

final verifyCountProvider = FutureProvider.autoDispose<int>(
  (ref) => _countPages(
    ref,
    registrarPageSize,
    (page) => ref.watch(registrarQueueProvider(page).future),
  ),
);

final confirmCountProvider = FutureProvider.autoDispose<int>(
  (ref) => _countPages(
    ref,
    registrarPageSize,
    (page) => ref.watch(registrarFinalQueueProvider(page).future),
  ),
);

final pendingCountProvider = FutureProvider.autoDispose<int>(
  (ref) => _countPages(
    ref,
    pendingRequestPageSize,
    (page) => ref.watch(pendingRequestsProvider(page).future),
  ),
);
