import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/supabase_provider.dart';
import '../../core/utils/app_error.dart';

const photoUploadMessage =
    "We couldn't upload your photo. Please try again, or open this page in Chrome or Safari.";

/// Retain the failing step across picker, Storage and UI boundaries.
class PhotoFailure implements Exception {
  const PhotoFailure(this.stage, this.cause);
  final String stage;
  final Object cause;
}

Future<T> photoStep<T>(String stage, Future<T> Function() action) async {
  try {
    return await action();
  } on PhotoFailure {
    rethrow;
  } catch (error) {
    throw PhotoFailure(stage, error);
  }
}

/// Structured diagnostics deliberately exclude filenames, URLs (including signed
/// tokens), email addresses, image bytes and arbitrary server exception messages.
Map<String, dynamic> photoDiagnostic(Object failure, String fallbackStage) {
  final error = failure is PhotoFailure ? failure.cause : failure;
  final stage = failure is PhotoFailure ? failure.stage : fallbackStage;
  String kind = 'exception';
  String? code;
  int? status;
  if (error is StorageException) {
    kind = 'storage';
    status = int.tryParse(error.statusCode ?? '');
    code = error.error;
  } else if (error is PostgrestException) {
    kind = 'database';
    code = error.code;
  } else if (error is PlatformException) {
    kind = 'platform';
    code = error.code;
  } else if (error is NetworkImageLoadException) {
    kind = 'image_load';
    status = error.statusCode;
  }
  // Match known causes locally; never send the original exception text.
  final message = (error is AppException ? error.message : error.toString())
      .toLowerCase();
  final reason = switch (message) {
    _ when message.contains('blob') => 'local_blob_read_failed',
    _ when message.contains('bucket') && message.contains('not found') =>
      'bucket_missing',
    _ when message.contains('row-level security') => 'storage_policy_denied',
    _ when message.contains('jwt') => 'session_rejected',
    _ when message.contains('object not found') => 'object_missing',
    _ when message.contains('photo_path') => 'profile_photo_column_failed',
    _ when message.contains('set_own_profile_photo') => 'photo_rpc_failed',
    _ when message.contains('jpeg or png') => 'unsupported_or_corrupt_photo',
    _ when message.contains('15mb') => 'source_too_large',
    _ when message.contains('300kb') => 'output_too_large',
    _
        when message.contains('failed to fetch') ||
            message.contains('xmlhttprequest') ||
            message.contains('clientexception') =>
      'network_or_cors_failed',
    _ => 'operation_failed',
  };
  return {
    'p_stage': stage,
    'p_exception_type': kind,
    'p_reason': reason,
    'p_http_status': status != null && status >= 0 && status <= 599
        ? status
        : null,
    'p_error_code':
        code != null && RegExp(r'^[A-Za-z0-9_]{1,64}$').hasMatch(code)
        ? code
        : null,
  };
}

final photoDiagnosticsProvider = Provider<PhotoDiagnostics>(
  (ref) => PhotoDiagnostics(ref.watch(supabaseClientProvider)),
);

class PhotoDiagnostics {
  const PhotoDiagnostics(this.client);
  final SupabaseClient? client;

  Future<void> record(Object failure, String fallbackStage) async {
    final fields = photoDiagnostic(failure, fallbackStage);
    if (kDebugMode) debugPrint('Profile photo failure: $fields');
    if (client?.auth.currentUser == null) return;
    try {
      // Server validates active staff, limits writes and allows only Admin reads.
      await client!
          .rpc('record_staff_photo_failure', params: fields)
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      // Offline clients cannot report; diagnostics must never block retry/logout.
      if (kDebugMode) {
        debugPrint('Profile photo diagnostic could not be saved.');
      }
    }
  }
}
