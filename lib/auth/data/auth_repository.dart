import 'package:flutter_riverpod/flutter_riverpod.dart';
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
  Future<void> verifyRecoveryCode(
    String email,
    String code, {
    bool invite = false,
  });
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
  Future<void> sendPasswordReset(String email) async {
    await _client.functions.invoke(
      'staff-password-recovery',
      body: {'action': 'send', 'email': email.trim().toLowerCase()},
    );
  }

  Future<void> _verifyRecovery(Map<String, dynamic> body) async {
    final response = await _client.functions.invoke(
      'staff-password-recovery',
      body: {'action': 'verify', ...body},
    );
    final token = response.data is Map ? response.data['refresh_token'] : null;
    if (token is! String || token.isEmpty) {
      throw const AppException('Could not verify the email. Please try again.');
    }
    await _client.auth.setSession(token);
    if (!isRecoverySession) {
      await signOut();
      throw const AppException('This link has expired. Request a new one.');
    }
  }

  @override
  Future<void> verifyRecoveryCode(
    String email,
    String code, {
    bool invite = false,
  }) => _verifyRecovery({
    'email': email.trim().toLowerCase(),
    'code': code,
    'type': invite ? 'invite' : 'recovery',
  });

  @override
  Future<void> openRecoveryLink(Uri uri) async {
    if (!isPasswordResetLink(uri)) {
      throw const AppException('Invalid password reset link.');
    }
    final hash = uri.queryParameters['token_hash'];
    final type = uri.queryParameters['type'];
    if (hash == null || !const ['invite', 'recovery'].contains(type)) {
      throw const AppException('This link has expired. Request a new one.');
    }
    // Supabase verifyOtp runs on the server so real failures can be recorded
    // privately. No PKCE code or verifier is read from the requesting browser.
    await _verifyRecovery({'token_hash': hash, 'type': type});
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
    Map<String, dynamic>? row;
    try {
      row = await _client
          .from('profiles')
          .select(StaffProfile.selectColumns)
          .eq('id', id)
          .maybeSingle();
    } on PostgrestException catch (error) {
      if (error.code != '42501') rethrow;
      await signOut();
      return null;
    }
    if (row == null) {
      // Revoked sessions cannot read even their own profile. Clear local state.
      await signOut();
      return null;
    }
    return StaffProfile.fromJson(row);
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
