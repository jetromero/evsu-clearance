import 'dart:async';

import 'package:evsu_clearance/auth/application/auth_controller.dart';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_repositories.dart';

void main() {
  test('First login gates every protected route for every role', () {
    for (final role in StaffRole.values) {
      final state = AccessState(
        AccessStatus.ready,
        profile: testProfile(role: role, mustChange: true),
      );
      for (final path in [
        '/',
        '/auth/login',
        '/staff',
        '/registrar',
        '/admin',
        '/admin/create',
      ]) {
        expect(accessRedirect(state, path), '/auth/change-password');
      }
      expect(accessRedirect(state, '/auth/change-password'), isNull);
    }
  });

  test('Users can only enter their own role routes', () {
    for (final role in StaffRole.values) {
      final state = AccessState(
        AccessStatus.ready,
        profile: testProfile(role: role),
      );
      expect(accessRedirect(state, role.homePath), isNull);
      for (final other in StaffRole.values.where((r) => r != role)) {
        expect(accessRedirect(state, other.homePath), role.homePath);
      }
      expect(
        accessRedirect(state, '/admin/create'),
        role == StaffRole.admin ? null : role.homePath,
      );
    }
    expect(
      accessRedirect(
        const AccessState(AccessStatus.signedOut),
        '/admin/create',
      ),
      '/auth/login',
    );
    for (final status in [AccessStatus.blocked, AccessStatus.failed]) {
      expect(accessRedirect(AccessState(status), '/admin'), '/auth/blocked');
    }
  });

  test('Missing, inactive, and failed profiles fail closed', () async {
    for (final profile in [null, testProfile(active: false), testProfile()]) {
      final repo = FakeAuthRepository(profile: profile, signedIn: true)
        ..failLoad = profile?.isActive == true;
      final container = ProviderContainer(
        overrides: [authRepositoryProvider.overrideWithValue(repo)],
      );
      container.listen(authControllerProvider, (_, _) {});
      await container.read(authControllerProvider.notifier).refresh();
      // Let the initial restoration callback complete too.
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(authControllerProvider).status,
        profile?.isActive == true ? AccessStatus.failed : AccessStatus.blocked,
      );
      container.dispose();
      await repo.events.close();
    }
  });

  test('A slow profile response cannot restore access after logout', () async {
    final repo = FakeAuthRepository(profile: testProfile(), signedIn: true)
      ..pendingProfile = Completer<StaffProfile?>();
    final container = ProviderContainer(
      overrides: [authRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    addTearDown(repo.events.close);
    container.listen(authControllerProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    await container.read(authControllerProvider.notifier).signOut();
    repo.pendingProfile!.complete(testProfile());
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(authControllerProvider).status,
      AccessStatus.signedOut,
    );
  });

  test('Deactivation is detected on refresh and removes role access', () async {
    final repo = FakeAuthRepository(profile: testProfile(), signedIn: true);
    final container = ProviderContainer(
      overrides: [authRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    addTearDown(repo.events.close);
    container.listen(authControllerProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    expect(container.read(authControllerProvider).status, AccessStatus.ready);
    repo.profile = testProfile(active: false);
    await container.read(authControllerProvider.notifier).refresh();
    expect(container.read(authControllerProvider).status, AccessStatus.blocked);
  });
}
