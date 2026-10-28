import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/supabase_provider.dart';
import '../../core/utils/app_error.dart';
import '../domain/staff_profile.dart';

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => SupabaseAuthRepository(ref.watch(supabaseClientProvider)),
);

/// This small interface also lets tests exercise real screens without accounts.
abstract class AuthRepository {
  bool get isConfigured;
  String? get userId;
  Stream<void> get changes;
  Future<void> signIn(String email, String password);
  Future<void> signOut();
  Future<StaffProfile?> loadProfile();
  Future<void> changeFirstPassword(String currentPassword, String newPassword);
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
  Stream<void> get changes =>
      client?.auth.onAuthStateChange.map((_) {}) ?? const Stream<void>.empty();

  @override
  Future<void> signIn(String email, String password) async {
    await _client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
  }

  @override
  Future<void> signOut() async {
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
