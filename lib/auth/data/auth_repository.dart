import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/supabase_provider.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/utils/app_error.dart';
import '../domain/staff_profile.dart';
import '../domain/recovery_links.dart';

enum StaffAuthEvent { changed, passwordRecovery, signedOut }

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => SupabaseAuthRepository(ref.watch(supabaseClientProvider)),
);

/// This small interface also lets tests exercise real screens without accounts.
abstract class AuthRepository {
  bool get isConfigured;
  String? get userId;
  Stream<StaffAuthEvent> get changes;
  bool get isRecoverySession;
  Future<void> signIn(String email, String password);
  Future<void> signOut();
  Future<StaffProfile?> loadProfile();
  Future<void> changeFirstPassword(String currentPassword, String newPassword);
  Future<void> sendPasswordReset(String email);
  Future<void> openRecoveryLink(Uri uri);
  Future<void> finishPasswordRecovery(String password);
}

class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this.client);
  final SupabaseClient? client;

  SupabaseClient get _client =>
      client ??
      (throw const AppException(
        'Sign-in is unavailable until Supabase is configured.',
      ));

  @override
  bool get isConfigured => client != null;
  @override
  String? get userId => client?.auth.currentUser?.id;
  @override
  Stream<StaffAuthEvent> get changes =>
      client?.auth.onAuthStateChange.map(
        (state) => switch (state.event) {
          AuthChangeEvent.passwordRecovery => StaffAuthEvent.passwordRecovery,
          AuthChangeEvent.signedOut => StaffAuthEvent.signedOut,
          _ => StaffAuthEvent.changed,
        },
      ) ??
      const Stream<StaffAuthEvent>.empty();

  @override
  bool get isRecoverySession =>
      isRecoveryAccessToken(client?.auth.currentSession?.accessToken);

  @override
  Future<void> sendPasswordReset(String email) =>
      _client.auth.resetPasswordForEmail(
        email.trim(),
        redirectTo: passwordResetRedirectFor(isWeb: kIsWeb, baseUri: Uri.base),
      );

  @override
  Future<void> openRecoveryLink(Uri uri) async {
    if (!isPasswordResetLink(uri)) {
      throw const AppException('Invalid password reset link.');
    }
    // The SDK exchanges the PKCE code or validates tokens from an Admin-sent
    // recovery email. URI "type=recovery" alone is never sufficient proof.
    await _client.auth.getSessionFromUrl(uri);
    if (!isRecoverySession) {
      throw const AppException('This link is not a password recovery session.');
    }
  }

  @override
  Future<void> finishPasswordRecovery(String password) async {
    if (!isRecoverySession) {
      throw const AppException('Open a fresh password reset email first.');
    }
    final result = await _client.functions.invoke(
      'complete-password-recovery',
      body: {'new_password': password},
    );
    if (result.data is! Map || result.data['changed'] != true) {
      throw const AppException(
        'Password recovery did not finish. Please try again.',
      );
    }
  }

  @override
  Future<void> signIn(String email, String password) async {
    await _client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
    await NotificationService.instance.registerStaff(newLogin: true);
  }

  @override
  Future<void> signOut() async {
    await NotificationService.instance.unregisterStaff();
    await client?.auth.signOut(scope: SignOutScope.local);
  }

  @override
  Future<StaffProfile?> loadProfile() async {
    final id = userId;
    if (id == null) return null;
    final row = await _client
        .from('profiles')
        .select(StaffProfile.selectColumns)
        .eq('id', id)
        .maybeSingle();
    return row == null ? null : StaffProfile.fromJson(row);
  }

  @override
  Future<void> changeFirstPassword(
    String currentPassword,
    String newPassword,
  ) async {
    final result = await _client.functions.invoke(
      'complete-password-change',
      body: {'current_password': currentPassword, 'new_password': newPassword},
    );
    if (result.data is! Map || result.data['changed'] != true) {
      throw const AppException(
        'Password setup did not finish. Please try again.',
      );
    }
  }
}
