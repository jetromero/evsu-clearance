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
  final events = StreamController<StaffAuthEvent>.broadcast(sync: true);
  @override
  bool isRecoverySession = false;
  bool failRecoveryLink = false;
  int openedLinks = 0;
  int resetEmails = 0;
  @override
  Future<void> verifyRecoveryCode(
    String email,
    String code, {
    bool invite = false,
  }) async {
    await openRecoveryLink(
      Uri.parse('ph.edu.evsu.clearance://auth/reset-password'),
    );
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    resetEmails++;
  }

  @override
  Future<void> openRecoveryLink(Uri uri) async {
    openedLinks++;
    if (failRecoveryLink) {
      throw const AppException('This link has expired. Request a new one.');
    }
    _signedIn = true;
    isRecoverySession = true;
    events.add(StaffAuthEvent.passwordRecovery);
  }

  @override
  Future<void> finishPasswordRecovery(String password) async {
    if (failPassword) {
      throw const AppException('Password could not be changed.');
    }
    passwordChanges++;
    profile = testProfile(role: profile!.role, id: profile!.id);
  }

  @override
  bool get isConfigured => true;
  @override
  String? get userId => _signedIn ? profile?.id ?? 'no-profile-user' : null;
  @override
  Stream<StaffAuthEvent> get changes => events.stream;
  @override
  Future<void> signIn(String email, String password) async {
    if (failLogin) throw const AppException('Email or password is incorrect.');
    _signedIn = true;
    isRecoverySession = false;
    events.add(StaffAuthEvent.changed);
  }

  @override
  Future<void> signOut() async {
    _signedIn = false;
    isRecoverySession = false;
    events.add(StaffAuthEvent.signedOut);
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
  int reassignments = 0;
  List<String?>? lastReassignment;
  @override
  Future<void> reassignPosition(
    String positionId,
    String staffId,
    String? departmentId,
  ) async {
    reassignments++;
    lastReassignment = [positionId, staffId, departmentId];
  }

  int creations = 0;
  int toggles = 0;
  bool failCreate = false;
  int resetEmails = 0;
  List<String>? changedEmail;
  @override
  Future<void> changeEmail(String id, String email) async {
    changedEmail = [id, email];
  }

  @override
  Future<void> sendPasswordReset(String id) async {
    resetEmails++;
  }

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
