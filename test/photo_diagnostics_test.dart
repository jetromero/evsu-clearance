import 'package:evsu_clearance/profile/data/photo_diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test(
    'Preserves the failing step and actual Storage status without secrets',
    () {
      const error = PhotoFailure(
        'upload',
        StorageException(
          'new row violates row-level security: private-file.jpg token=secret',
          statusCode: '403',
          error: 'Unauthorized',
        ),
      );
      final report = photoDiagnostic(error, 'pick');
      expect(report['p_stage'], 'upload');
      expect(report['p_http_status'], 403);
      expect(report['p_error_code'], 'Unauthorized');
      expect(report['p_reason'], 'storage_policy_denied');
      expect(report.toString(), isNot(contains('secret')));
      expect(report.toString(), isNot(contains('private-file')));
    },
  );

  test('Blob and database failures are distinct; no invented HTTP status', () {
    expect(
      photoDiagnostic(
        Exception('Could not load Blob from its URL.'),
        'read_bytes',
      )['p_reason'],
      'local_blob_read_failed',
    );
    final report = photoDiagnostic(
      const PostgrestException(
        message: 'Could not find set_own_profile_photo',
        code: 'PGRST202',
      ),
      'save_path',
    );
    expect(report['p_reason'], 'photo_rpc_failed');
    expect(report['p_error_code'], 'PGRST202');
    expect(report['p_http_status'], isNull);
  });

  test('Step boundaries preserve the original exception', () async {
    final original = Exception('internal');
    try {
      await photoStep(
        'pick',
        () => photoStep<void>('read_bytes', () async => throw original),
      );
      fail('Expected photo failure');
    } on PhotoFailure catch (error) {
      expect(error.stage, 'read_bytes');
      expect(error.cause, same(original));
    }
  });
}
