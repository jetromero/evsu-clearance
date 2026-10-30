import 'dart:convert';
import 'dart:io';

import 'package:evsu_clearance/core/utils/app_error.dart';
import 'package:evsu_clearance/registrar/data/registrar_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late HttpServer server;
  late SupabaseClient client;
  late SupabaseRegistrarFinalRepository repository;
  late List<(String, Map<String, dynamic>)> calls;
  Object? confirmation;
  bool missingMigration = false;

  setUp(() async {
    calls = [];
    missingMigration = false;
    confirmation = {
      'request_id': 'final-1',
      'status': 'completed',
      'completed_at': '2026-10-30T02:00:00Z',
    };
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body =
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
      calls.add((request.uri.path, body));
      request.response.headers.contentType = ContentType.json;
      if (missingMigration) {
        request.response.statusCode = HttpStatus.notFound;
        request.response.write(
          jsonEncode({'code': 'PGRST202', 'message': 'Function not found'}),
        );
      } else if (request.uri.path ==
          '/rest/v1/rpc/list_registrar_final_requests') {
        request.response.write(
          jsonEncode([
            {
              'id': 'final-1',
              'reference_code': 'EVSU-ABC23456',
              'student_name': 'Test Student',
              'student_id': '2026-001',
              'programs': {'name': 'Test Program'},
              'academic_terms': {'name': 'Test Term'},
              'student_type_code': 'alumni',
              'undergraduate_category': null,
              'submitted_at': '2026-10-28',
              'ready_at': '2026-10-29',
              'approval_count': 3,
            },
          ]),
        );
      } else if (request.uri.path ==
          '/rest/v1/rpc/confirm_clearance_completion') {
        request.response.write(jsonEncode(confirmation));
      } else {
        request.response.statusCode = HttpStatus.notFound;
        request.response.write('{}');
      }
      await request.response.close();
    });
    client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'test-public-key',
    );
    repository = SupabaseRegistrarFinalRepository(client);
  });

  tearDown(() async {
    await client.dispose();
    await server.close(force: true);
  });

  test(
    'Queue sends the selected page to the RPC and parses its actual response shape',
    () async {
      final requests = await repository.listReady(2);
      expect(calls.single.$1, '/rest/v1/rpc/list_registrar_final_requests');
      expect(calls.single.$2, {'p_page': 2});
      expect(requests.single.name, 'Test Student');
      expect(requests.single.program, 'Test Program');
      expect(requests.single.kind, 'Graduated');
      expect(requests.single.approvalCount, 3);
      expect(requests.single.readyDate, 'Oct 29, 2026');
    },
  );

  test(
    'Completion uses the requested ID and returns the server timestamp',
    () async {
      expect(await repository.confirm('final-1'), '2026-10-30T02:00:00Z');
      expect(calls.single.$1, '/rest/v1/rpc/confirm_clearance_completion');
      expect(calls.single.$2, {'p_request_id': 'final-1'});
    },
  );

  test(
    'Missing completion date never reports a successful completion',
    () async {
      confirmation = {'status': 'completed'};
      await expectLater(
        repository.confirm('final-1'),
        throwsA(isA<AppException>()),
      );
    },
  );

  test('Unapplied migration gives a useful setup message', () async {
    missingMigration = true;
    await expectLater(
      repository.listReady(0),
      throwsA(
        isA<AppException>().having(
          (error) => error.message,
          'message',
          contains('migration 007'),
        ),
      ),
    );
  });
}
