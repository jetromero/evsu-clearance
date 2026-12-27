import 'package:flutter/painting.dart';
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/application/auth_controller.dart';
import '../../core/config/supabase_provider.dart';
import '../../core/utils/app_error.dart';
import 'photo_diagnostics.dart';

abstract class ProfilePhotoRepository {
  Future<bool> claimPrompt();
  Future<String> signedUrl(String path);
  Future<void> upload(String ownerId, Uint8List jpeg, {String? previousPath});
  Future<void> remove(String ownerId, String path);
}

final profilePhotoRepositoryProvider = Provider<ProfilePhotoRepository>(
  (ref) => SupabaseProfilePhotoRepository(ref.watch(supabaseClientProvider)),
);

// Changing accounts or signing out disposes every cached private signed URL.
final profilePhotoUrlProvider = FutureProvider.autoDispose
    .family<String, String>((ref, path) async {
      final access = ref.watch(authControllerProvider);
      if (access.status != AccessStatus.ready ||
          access.isRecovery ||
          access.profile == null ||
          access.profile!.mustChangePassword ||
          !access.profile!.isActive) {
        throw const AppException('Sign in to view staff photos.');
      }
      ref.keepAlive();
      final timer = Timer(const Duration(minutes: 4), ref.invalidateSelf);
      ref.onDispose(timer.cancel);
      final diagnostics = ref.read(photoDiagnosticsProvider);
      late String url;
      try {
        url = await ref.watch(profilePhotoRepositoryProvider).signedUrl(path);
      } catch (error) {
        unawaited(diagnostics.record(error, 'signed_url'));
        rethrow;
      }
      // Decode once before handing the URL to an avatar. The image cache and
      // account-scoped provider keep navigation from reloading private photos.
      final stream = NetworkImage(url).resolve(ImageConfiguration.empty);
      final decoded = Completer<void>();
      late ImageStreamListener listener;
      listener = ImageStreamListener(
        (_, _) {
          if (!decoded.isCompleted) decoded.complete();
        },
        onError: (Object error, StackTrace? stack) {
          if (!decoded.isCompleted) decoded.completeError(error, stack);
        },
      );
      stream.addListener(listener);
      try {
        await decoded.future;
      } catch (error) {
        unawaited(diagnostics.record(error, 'image_load'));
        rethrow;
      } finally {
        stream.removeListener(listener);
      }
      return url;
    });

class SupabaseProfilePhotoRepository implements ProfilePhotoRepository {
  SupabaseProfilePhotoRepository(this.client);
  final SupabaseClient? client;
  SupabaseClient get _db =>
      client ?? (throw const AppException('Supabase is not configured.'));
  StorageFileApi get _bucket => _db.storage.from('staff-photos');

  @override
  Future<bool> claimPrompt() async =>
      await _db.rpc('claim_profile_photo_prompt') == true;

  @override
  Future<String> signedUrl(String path) =>
      photoStep('signed_url', () => _bucket.createSignedUrl(path, 300));

  @override
  Future<void> upload(
    String ownerId,
    Uint8List jpeg, {
    String? previousPath,
  }) async {
    if (_db.auth.currentUser?.id != ownerId) {
      throw const AppException('Sign in again before changing your photo.');
    }
    if (jpeg.length >= 300 * 1024) {
      throw const AppException('The photo must be under 300KB.');
    }
    final path = '$ownerId/${DateTime.now().microsecondsSinceEpoch}.jpg';
    await photoStep(
      'upload',
      () => _bucket.uploadBinary(
        path,
        jpeg,
        fileOptions: const FileOptions(
          contentType: 'image/jpeg',
          cacheControl: '0',
        ),
      ),
    );
    await photoStep('save_path', () async {
      await _db.rpc('set_own_profile_photo', params: {'p_path': path});
    });
    if (previousPath != null) {
      try {
        await _bucket.remove([previousPath]);
      } catch (_) {
        // A cleanup failure must not turn a successfully saved photo into an error.
        // The old object is still private and no longer used by any avatar.
      }
    }
  }

  @override
  Future<void> remove(String ownerId, String path) async {
    await _bucket.remove([path]);
    await _db.rpc(
      'clear_profile_photo',
      params: {'p_profile_id': ownerId, 'p_path': path},
    );
  }
}
