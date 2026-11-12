import 'dart:convert';
import 'dart:io';

import 'package:evsu_clearance/registrar/data/registrar_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late HttpServer server;
  late SupabaseClient client;
  late SupabaseRegistrarRepository repository;
  final calls = <(String, Map<String, dynamic>)>[];
  final row = {
    'id': 'request-1',
    'reference_code': 'EVSU-12345678',
    'student_name': 'Test Student',
    'student_id': '2026-001',
    'birthdate': '2000-01-02',
    'email': 'test@example.invalid',
    'student_type_code': 'alumni',
    'submitted_at': '2026-11-03',
    'programs': {'name': 'Test Program'},
    'academic_terms': {'name': 'Test Term'},
  };
  setUp(() async {
    calls.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body =
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
      calls.add((request.uri.path, body));
      request.response.headers.contentType = ContentType.json;
      final result = switch (request.uri.path.split('/').last) {
        'list_registrar_verification_requests' => [row],
        'get_registrar_review_request' => row,
        'reject_reviewed_clearance_request' => {'status': 'rejected'},
        _ => null,
      };
      request.response.write(jsonEncode(result));
      await request.response.close();
    });
    client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'test-public-key',
    );
    repository = SupabaseRegistrarRepository(client);
  });
  tearDown(() async {
    await client.dispose();
    await server.close(force: true);
  });

  test(
    'Verification uses the guarded RPC and preserves identity fields for Registrar',
    () async {
      final rows = await repository.listSubmitted(2);
      expect(
        calls.single.$1,
        '/rest/v1/rpc/list_registrar_verification_requests',
      );
      expect(calls.single.$2, {'p_page': 2});
      expect(rows.single.birthdate, 'Jan 2, 2000');
      expect(rows.single.email, 'test@example.invalid');
    },
  );
  test('Final rejection carries the exact viewed status', () async {
    await repository.loadSubmitted(
      'request-1',
      status: 'awaiting_final_confirmation',
    );
    await repository.reject(
      'request-1',
      ' Return documents ',
      status: 'awaiting_final_confirmation',
    );
    expect(calls.first.$1, '/rest/v1/rpc/get_registrar_review_request');
    expect(calls.last.$1, '/rest/v1/rpc/reject_reviewed_clearance_request');
    expect(calls.last.$2, {
      'p_request_id': 'request-1',
      'p_expected_status': 'awaiting_final_confirmation',
      'p_expected_step': null,
      'p_remarks': 'Return documents',
    });
  });
  test(
    'In-progress requests cannot load or submit a Registrar rejection',
    () async {
      expect(
        await repository.loadSubmitted(
          'request-1',
          status: 'in_progress',
          step: 3,
        ),
        isNull,
      );
      await expectLater(
        repository.reject('request-1', 'No', status: 'in_progress', step: 3),
        throwsA(isA<Exception>()),
      );
      expect(calls, isEmpty);
    },
  );
}
