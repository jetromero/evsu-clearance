import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/staff_profile.dart';
import '../../core/config/supabase_provider.dart';
import '../../core/utils/app_error.dart';

const staffPageSize = 25;

class DirectoryOption {
  const DirectoryOption(this.id, this.name, {this.departmentScoped = false});
  final String id;
  final String name;
  final bool departmentScoped;
  factory DirectoryOption.fromJson(Map<String, dynamic> row) => DirectoryOption(
    row['id'] as String,
    row['name'] as String,
    departmentScoped: row['is_department_scoped'] == true,
  );
}

class AccountOptions {
  const AccountOptions(this.positions, this.departments);
  final List<DirectoryOption> positions;
  final List<DirectoryOption> departments;
}

class CreatedAccount {
  const CreatedAccount(this.email, this.temporaryPassword);
  final String email;
  final String temporaryPassword;
}

abstract class AdminRepository {
  Future<List<StaffProfile>> listStaff(int page);
  Future<AccountOptions> loadOptions();
  Future<CreatedAccount> createStaff({
    required String name,
    required String email,
    required StaffRole role,
    String? positionId,
    String? departmentId,
  });
  Future<void> reassignPosition(
    String positionId,
    String staffId,
    String? departmentId,
  );
  Future<void> setActive(String id, bool active);
  Future<void> sendPasswordReset(String id);
  Future<void> changeEmail(String id, String email);
}

final adminRepositoryProvider = Provider<AdminRepository>(
  (ref) => SupabaseAdminRepository(ref.watch(supabaseClientProvider)),
);

// Clearing the authenticated Admin also invalidates cached directory data.
String? _adminId(AccessState state) =>
    state.status == AccessStatus.ready &&
        !state.isRecovery &&
        state.profile?.role == StaffRole.admin &&
        state.profile!.isActive &&
        !state.profile!.mustChangePassword
    ? state.profile!.id
    : null;

final staffPageProvider = FutureProvider.autoDispose
    .family<List<StaffProfile>, int>((ref, page) {
      if (ref.watch(authControllerProvider.select(_adminId)) == null) {
        throw const AppException('Admin access is required.');
      }
      return ref.watch(adminRepositoryProvider).listStaff(page);
    });

final accountOptionsProvider = FutureProvider.autoDispose<AccountOptions>((
  ref,
) {
  ref.keepAlive();
  if (ref.watch(authControllerProvider.select(_adminId)) == null) {
    throw const AppException('Admin access is required.');
  }
  return ref.watch(adminRepositoryProvider).loadOptions();
});

class SupabaseAdminRepository implements AdminRepository {
  SupabaseAdminRepository(this.client);
  final SupabaseClient? client;
  SupabaseClient get _client =>
      client ?? (throw const AppException('Supabase is not configured.'));

  @override
  Future<void> changeEmail(String id, String email) async {
    final response = await _client.functions.invoke(
      'admin-change-staff-email',
      body: {'profile_id': id, 'email': email.trim().toLowerCase()},
    );
    if (response.data is! Map || response.data['changed'] != true) {
      throw const AppException(
        'The email change was not confirmed. Refresh the staff list.',
      );
    }
  }

  @override
  Future<void> sendPasswordReset(String id) async {
    final response = await _client.functions.invoke(
      'admin-reset-staff-password',
      body: {'profile_id': id},
    );
    if (response.data is! Map || response.data['sent'] != true) {
      throw const AppException(
        'The reset email was not confirmed. Please try again.',
      );
    }
  }

  @override
  Future<List<StaffProfile>> listStaff(int page) async {
    final rows = await _client
        .from('profiles')
        .select(StaffProfile.selectColumns)
        .inFilter('role', ['staff', 'registrar'])
        .order('full_name')
        .order('id')
        .range(page * staffPageSize, (page + 1) * staffPageSize - 1);
    return rows.map(StaffProfile.fromJson).toList();
  }

  @override
  Future<AccountOptions> loadOptions() async {
    final results = await Future.wait([
      _client
          .from('positions')
          .select('id,name,is_department_scoped')
          .eq('is_active', true)
          .order('name'),
      _client
          .from('departments')
          .select('id,name')
          .eq('is_active', true)
          .order('name'),
    ]);
    return AccountOptions(
      results[0].map(DirectoryOption.fromJson).toList(),
      results[1].map(DirectoryOption.fromJson).toList(),
    );
  }

  @override
  Future<CreatedAccount> createStaff({
    required String name,
    required String email,
    required StaffRole role,
    String? positionId,
    String? departmentId,
  }) async {
    final response = await _client.functions.invoke(
      'admin-create-staff',
      body: {
        'full_name': name.trim(),
        'email': email.trim(),
        'role': role.name,
        'position_id': positionId,
        'department_id': departmentId,
      },
    );
    final body = response.data;
    if (body is! Map ||
        body['email'] is! String ||
        body['temporary_password'] is! String) {
      throw const AppException(
        'The account service returned an unexpected response. Check the staff list before retrying.',
      );
    }
    return CreatedAccount(
      body['email'] as String,
      body['temporary_password'] as String,
    );
  }

  @override
  Future<void> reassignPosition(
    String positionId,
    String staffId,
    String? departmentId,
  ) async {
    try {
      await _client.rpc(
        'reassign_position',
        params: {
          'p_position_id': positionId,
          'p_staff_id': staffId,
          'p_department_id': departmentId,
        },
      );
    } on PostgrestException catch (error) {
      throw AppException(
        error.code == 'P0001'
            ? error.message
            : 'Position change could not be confirmed. Refresh the staff list before retrying.',
      );
    }
  }

  @override
  Future<void> setActive(String id, bool active) async {
    final response = await _client.functions.invoke(
      'admin-set-staff-active',
      body: {'profile_id': id, 'is_active': active},
    );
    if (response.data is! Map || response.data['is_active'] != active) {
      throw const AppException(
        'Account status was not confirmed. Refresh the staff list.',
      );
    }
  }
}

final reassignmentStaffProvider =
    FutureProvider.autoDispose<List<StaffProfile>>((ref) async {
      ref.keepAlive();
      if (ref.watch(authControllerProvider.select(_adminId)) == null) {
        throw const AppException('Admin access is required.');
      }
      final repository = ref.watch(adminRepositoryProvider);
      final staff = <StaffProfile>[];
      // Fetch every page so staff beyond the first 25 can also be selected.
      for (var page = 0; ; page++) {
        final batch = await repository.listStaff(page);
        staff.addAll(batch.where((p) => p.role == StaffRole.staff));
        if (batch.length < staffPageSize) return staff;
      }
    });
