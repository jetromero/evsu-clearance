import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/app_error.dart';
import '../data/auth_repository.dart';
import '../domain/staff_profile.dart';

enum AccessStatus { loading, signedOut, ready, blocked, failed }

class AccessState {
  const AccessState(this.status, {this.profile, this.message});
  final AccessStatus status;
  final StaffProfile? profile;
  final String? message;
}

final authControllerProvider = NotifierProvider<AuthController, AccessState>(
  AuthController.new,
);

class AuthController extends Notifier<AccessState> {
  int _revision = 0;
  String? _signedOutMessage;

  @override
  AccessState build() {
    final repository = ref.watch(authRepositoryProvider);
    // Refresh after session restoration, token refresh, sign-in, and sign-out.
    final subscription = repository.changes.listen(
      (_) {
        scheduleMicrotask(() {
          if (ref.mounted) refresh();
        });
      },
      onError: (Object error) {
        if (ref.mounted) {
          state = AccessState(AccessStatus.failed, message: userMessage(error));
        }
      },
    );
    ref.onDispose(subscription.cancel);
    if (repository.userId == null) {
      return const AccessState(AccessStatus.signedOut);
    }
    scheduleMicrotask(refresh);
    return const AccessState(AccessStatus.loading);
  }

  Future<void> refresh() async {
    if (!ref.mounted) return;
    final revision = ++_revision;
    final repository = ref.read(authRepositoryProvider);
    final id = repository.userId;
    if (id == null) {
      state = AccessState(AccessStatus.signedOut, message: _signedOutMessage);
      return;
    }
    if (state.profile?.id != id) {
      state = const AccessState(AccessStatus.loading);
    }
    try {
      final profile = await repository.loadProfile();
      // Ignore stale responses after logout or switching accounts.
      if (!ref.mounted || revision != _revision || repository.userId != id) {
        return;
      }
      if (profile == null || profile.id != id) {
        state = const AccessState(
          AccessStatus.blocked,
          message:
              'Your staff profile has not been set up. Contact your Admin.',
        );
      } else if (!profile.isActive) {
        state = const AccessState(
          AccessStatus.blocked,
          message: 'Your account is deactivated. Contact your Admin.',
        );
      } else {
        state = AccessState(AccessStatus.ready, profile: profile);
      }
    } catch (error) {
      if (ref.mounted && revision == _revision) {
        state = AccessState(AccessStatus.failed, message: userMessage(error));
      }
    }
  }

  Future<void> signIn(String email, String password) async {
    _signedOutMessage = null;
    await ref.read(authRepositoryProvider).signIn(email, password);
    if (ref.mounted) await refresh();
  }

  Future<void> signOut({String? message}) async {
    _signedOutMessage = message;
    await ref.read(authRepositoryProvider).signOut();
    if (ref.mounted) await refresh();
  }

  Future<void> completePasswordChange(String current, String next) async {
    await ref.read(authRepositoryProvider).changeFirstPassword(current, next);
    if (!ref.mounted) return;
    await signOut(message: 'Password changed. Sign in with your new password.');
  }
}

/// Central route guard. The backend independently checks the same permissions.
String? accessRedirect(AccessState state, String path) {
  switch (state.status) {
    case AccessStatus.loading:
      return path == '/auth/check' ? null : '/auth/check';
    case AccessStatus.signedOut:
      return path == '/' || path == '/auth/login' ? null : '/auth/login';
    case AccessStatus.blocked:
    case AccessStatus.failed:
      return path == '/auth/blocked' ? null : '/auth/blocked';
    case AccessStatus.ready:
      final profile = state.profile!;
      if (profile.mustChangePassword) {
        return path == '/auth/change-password' ? null : '/auth/change-password';
      }
      final home = profile.role.homePath;
      final allowed =
          path == home ||
          (profile.role == StaffRole.admin && path == '/admin/create');
      return allowed ? null : home;
  }
}
