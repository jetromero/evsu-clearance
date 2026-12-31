import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/app_error.dart';
import '../data/auth_repository.dart';
import '../domain/staff_profile.dart';
import '../domain/recovery_links.dart';

enum AccessStatus { loading, signedOut, ready, blocked, failed, recoveryFailed }

class AccessState {
  const AccessState(
    this.status, {
    this.profile,
    this.message,
    this.isRecovery = false,
    this.returnHomeAfterLogout = false,
  });
  final AccessStatus status;
  final StaffProfile? profile;
  final String? message;
  final bool isRecovery;
  final bool returnHomeAfterLogout;
}

final authControllerProvider = NotifierProvider<AuthController, AccessState>(
  AuthController.new,
);

class AuthController extends Notifier<AccessState> {
  int _revision = 0;
  String? _signedOutMessage;
  bool _processingRecoveryLink = false;
  bool _signingOut = false;
  bool _recoveryRequested = false;
  String? _recoveryLinkError;

  @override
  AccessState build() {
    final repository = ref.watch(authRepositoryProvider);
    // Refresh after session restoration, token refresh, sign-in, and sign-out.
    final subscription = repository.changes.listen(
      (event) {
        if (event == StaffAuthEvent.passwordRecovery) _recoveryRequested = true;
        if (event == StaffAuthEvent.signedOut && !_processingRecoveryLink) {
          _recoveryRequested = false;
        }
        scheduleMicrotask(() {
          if (ref.mounted && !_processingRecoveryLink && !_signingOut) {
            refresh();
          }
        });
      },
      onError: (Object error) {
        if (ref.mounted && !_processingRecoveryLink) {
          state = AccessState(AccessStatus.failed, message: userMessage(error));
        }
      },
    );
    ref.onDispose(subscription.cancel);
    // An Admin can revoke another browser's session by changing its email.
    // Server access stops immediately; clear the open screen on the next check.
    final sessionCheck = Timer.periodic(const Duration(seconds: 30), (_) {
      if (ref.mounted && state.status == AccessStatus.ready) {
        refresh(background: true);
      }
    });
    ref.onDispose(sessionCheck.cancel);
    if (repository.userId == null) {
      return const AccessState(AccessStatus.signedOut);
    }
    scheduleMicrotask(refresh);
    return const AccessState(AccessStatus.loading);
  }

  Future<void> refresh({bool background = false}) async {
    if (!ref.mounted || _processingRecoveryLink || _signingOut) return;
    if (_recoveryLinkError != null) {
      state = AccessState(
        AccessStatus.recoveryFailed,
        message: _recoveryLinkError,
      );
      return;
    }
    final revision = ++_revision;
    final repository = ref.read(authRepositoryProvider);
    final id = repository.userId;
    if (id == null) {
      state = AccessState(
        AccessStatus.signedOut,
        message: _signedOutMessage,
        returnHomeAfterLogout: state.returnHomeAfterLogout,
      );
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
        state = AccessState(
          AccessStatus.ready,
          profile: profile,
          isRecovery: _recoveryRequested || repository.isRecoverySession,
        );
      }
    } catch (error) {
      // A temporary network outage during polling must not replace an open
      // screen. Revoked access is handled by loadProfile/signOut above.
      if (ref.mounted && revision == _revision && !background) {
        state = AccessState(AccessStatus.failed, message: userMessage(error));
      }
    }
  }

  Future<void> signIn(String email, String password) async {
    _signedOutMessage = null;
    _recoveryLinkError = null;
    _recoveryRequested = false;
    await ref.read(authRepositoryProvider).signIn(email, password);
    if (ref.mounted) await refresh();
  }

  Future<void> signOut({String? message}) async {
    _signedOutMessage = message;
    _recoveryLinkError = null;
    _recoveryRequested = false;
    if (_signingOut) return;
    _signingOut = true;
    ++_revision;
    try {
      await ref.read(authRepositoryProvider).signOut();
      if (ref.mounted) {
        state = AccessState(
          AccessStatus.signedOut,
          message: message,
          returnHomeAfterLogout: message == null,
        );
      }
    } finally {
      _signingOut = false;
    }
  }

  Future<void> completePasswordChange(String current, String next) async {
    await ref.read(authRepositoryProvider).changeFirstPassword(current, next);
    if (!ref.mounted) return;
    await signOut(message: 'Password changed. Sign in with your new password.');
  }

  Future<void> handleRecoveryLink(Uri uri) async {
    if (!isPasswordResetLink(uri) || _processingRecoveryLink) return;
    _processingRecoveryLink = true;
    _recoveryRequested = true;
    _recoveryLinkError = null;
    ++_revision; // invalidate profile reads started before the link arrived
    state = const AccessState(AccessStatus.loading);
    final repository = ref.read(authRepositoryProvider);
    try {
      await repository.openRecoveryLink(uri);
    } catch (error) {
      // Never display/log the URI, Auth tokens, or the raw callback error.
      _recoveryLinkError = userMessage(error);
      try {
        await repository.signOut();
      } catch (_) {
        /* Remain blocked locally. */
      }
      _recoveryRequested = false;
    } finally {
      _processingRecoveryLink = false;
    }
    if (ref.mounted) await refresh();
  }

  Future<void> verifyRecoveryCode(
    String email,
    String code, {
    bool invite = false,
  }) async {
    _processingRecoveryLink = true;
    _recoveryLinkError = null;
    ++_revision;
    try {
      await ref
          .read(authRepositoryProvider)
          .verifyRecoveryCode(email, code, invite: invite);
      _recoveryRequested = true;
    } finally {
      _processingRecoveryLink = false;
    }
    if (ref.mounted) await refresh();
  }

  Future<void> finishPasswordRecovery(String password) async {
    await ref.read(authRepositoryProvider).finishPasswordRecovery(password);
    if (!ref.mounted) return;
    await signOut(message: 'Password changed. Sign in with your new password.');
  }
}

/// Central route guard. The backend independently checks the same permissions.
String? accessRedirect(AccessState state, String path) {
  // The router redirects legacy bookmarks; apply the same role guard here.
  if (path == '/admin/reassign' || path.startsWith('/admin/reassign/')) {
    path = path.replaceFirst('/admin/reassign', '/admin/setup');
  }
  switch (state.status) {
    case AccessStatus.loading:
      return path == '/auth/check' ? null : '/auth/check';
    case AccessStatus.signedOut:
      return path == '/' ||
              path == '/auth/login' ||
              path == '/auth/forgot-password' ||
              path == '/student/request' ||
              path == '/student/resubmit' ||
              path == '/student/status'
          ? null
          : state.returnHomeAfterLogout
          ? '/'
          : '/auth/login';
    case AccessStatus.recoveryFailed:
      return path == '/auth/reset-password' ? null : '/auth/reset-password';
    case AccessStatus.blocked:
    case AccessStatus.failed:
      return path == '/auth/blocked' ? null : '/auth/blocked';
    case AccessStatus.ready:
      final profile = state.profile!;
      if (state.isRecovery) {
        return path == '/auth/reset-password' ? null : '/auth/reset-password';
      }
      if (profile.mustChangePassword) {
        return path == '/auth/change-password' ? null : '/auth/change-password';
      }
      final home = profile.role.homePath;
      final allowed =
          path == home ||
          path == '/profile' ||
          path == '/notifications' ||
          (profile.role == StaffRole.staff &&
              (path == '/staff/history' || path == '/staff/verify-qr')) ||
          ((profile.role == StaffRole.admin ||
                  profile.role == StaffRole.registrar) &&
              (path == '$home/requests' ||
                  path == '$home/analytics' ||
                  path == '$home/request-detail' ||
                  path == '$home/verify-qr')) ||
          ((path == '/analytics' || path == '/requests') &&
              (profile.role == StaffRole.admin ||
                  profile.role == StaffRole.registrar)) ||
          (profile.role == StaffRole.staff &&
              RegExp(r'^/staff/request/[^/]+$').hasMatch(path)) ||
          (profile.role == StaffRole.registrar &&
              (path == '/registrar/final' ||
                  RegExp(r'^/registrar/reject/[^/]+$').hasMatch(path))) ||
          (profile.role == StaffRole.admin &&
              (path == '/admin/create' ||
                  path == '/admin/setup' ||
                  const {
                    '/admin/setup/positions',
                    '/admin/setup/document_types',
                    '/admin/setup/clearance_purposes',
                    '/admin/setup/consent',
                    '/admin/setup/delegations',
                    '/admin/setup/hold_types',
                    '/admin/setup/domains',
                    '/admin/setup/settings',
                  }.contains(path)));
      return allowed ? null : home;
  }
}
