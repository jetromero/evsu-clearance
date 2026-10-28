import 'dart:async';

import 'package:evsu_clearance/admin/data/admin_repository.dart';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:evsu_clearance/core/utils/app_error.dart';

StaffProfile testProfile({
  StaffRole role = StaffRole.staff,
  bool mustChange = false,
  bool active = true,
  String id = 'test-user',
  String name = 'Test Staff',
}) => StaffProfile(
  id: id,
  fullName: name,
  email: 'staff@example.invalid',
  role: role,
  isActive: active,
  mustChangePassword: mustChange,
  positionId: role == StaffRole.staff ? 'accountant' : null,
  positionName: role == StaffRole.staff ? 'Accountant Designate' : null,
  departmentName: 'Test Department',
  departmentId: 'department',
);

class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({this.profile, bool signedIn = false})
    : _signedIn = signedIn;
  StaffProfile? profile;
  bool _signedIn;
  bool failLogin = false;
  bool failLoad = false;
  bool failPassword = false;
  int passwordChanges = 0;
  Completer<StaffProfile?>? pendingProfile;
  final events = StreamController<void>.broadcast(sync: true);
  @override
  bool get isConfigured => true;
  @override
  String? get userId => _signedIn ? profile?.id ?? 'no-profile-user' : null;
  @override
  Stream<void> get changes => events.stream;
  @override
  Future<void> signIn(String email, String password) async {
    if (failLogin) throw const AppException('Email or password is incorrect.');
    _signedIn = true;
    events.add(null);
  }

  @override
  Future<void> signOut() async {
    _signedIn = false;
    events.add(null);
  }

  @override
  Future<StaffProfile?> loadProfile() async {
    if (pendingProfile != null) return pendingProfile!.future;
    if (failLoad) throw const AppException('Could not verify account access.');
    return profile;
  }

  @override
  Future<void> changeFirstPassword(
    String currentPassword,
    String newPassword,
  ) async {
    passwordChanges++;
    if (failPassword) {
      throw const AppException('Password could not be changed.');
    }
    profile = testProfile(role: profile!.role, id: profile!.id);
  }
}

class FakeAdminRepository implements AdminRepository {
  List<StaffProfile> staff = [testProfile()];
  int creations = 0;
  int toggles = 0;
  bool failCreate = false;
  @override
  Future<List<StaffProfile>> listStaff(int page) async =>
      page == 0 ? List.of(staff) : [];
  @override
  Future<AccountOptions> loadOptions() async => const AccountOptions(
    [
      DirectoryOption('accountant', 'Accountant Designate'),
      DirectoryOption('head', 'Department Head', departmentScoped: true),
    ],
    [DirectoryOption('department', 'Test Department')],
  );
  @override
  Future<CreatedAccount> createStaff({
    required String name,
    required String email,
    required StaffRole role,
    String? positionId,
    String? departmentId,
  }) async {
    if (failCreate) throw const AppException('Account service unavailable.');
    creations++;
    staff.add(
      testProfile(id: 'created', name: name, role: role, mustChange: true),
    );
    return CreatedAccount(email, 'TemporaryTestPassword123!');
  }

  @override
  Future<void> setActive(String id, bool active) async {
    toggles++;
    staff = staff
        .map(
          (p) => p.id == id
              ? testProfile(
                  id: id,
                  name: p.fullName,
                  role: p.role,
                  active: active,
                  mustChange: p.mustChangePassword,
                )
              : p,
        )
        .toList();
  }
}
