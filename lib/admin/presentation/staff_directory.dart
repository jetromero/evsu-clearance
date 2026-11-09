import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/domain/staff_profile.dart';
import '../data/admin_repository.dart';

// Search every authorized page, rather than just the first 25 accounts.
final staffDirectoryProvider = FutureProvider.autoDispose<List<StaffProfile>>((
  ref,
) async {
  final staff = <StaffProfile>[];
  for (var page = 0; ; page++) {
    final batch = await ref.watch(staffPageProvider(page).future);
    if (!ref.mounted) return [];
    staff.addAll(batch);
    if (batch.length < staffPageSize) return staff;
  }
});

enum StaffFilter { all, signatories, registrar, inactive }

List<StaffProfile> filterStaff(
  List<StaffProfile> staff,
  String search,
  StaffFilter filter,
) {
  final query = search.trim().toLowerCase();
  return staff.where((profile) {
    final matches = switch (filter) {
      StaffFilter.all => true,
      StaffFilter.signatories => profile.role == StaffRole.staff,
      StaffFilter.registrar => profile.role == StaffRole.registrar,
      StaffFilter.inactive => !profile.isActive,
    };
    return matches &&
        [
          profile.fullName,
          profile.email,
          profile.positionName ?? '',
          profile.departmentName ?? '',
          profile.role.label,
        ].join(' ').toLowerCase().contains(query);
  }).toList();
}
