import 'dart:convert';
import 'dart:io';

import 'package:evsu_clearance/staff/data/staff_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late HttpServer server;
  late SupabaseClient client;
  late SupabaseStaffRepository repository;
  late List<Uri> queries;
  late List<Map<String, dynamic>> rows;

  setUp(() async {
    queries = [];
    rows = [
      {
        'id': 'request-1',
        'reference_code': 'EVSU-ABC23456',
        'student_name': 'Test Student',
        'student_id': '2026-001',
        'submitted_at': '2026-10-28T02:00:00Z',
        'current_step_order': 1,
        'student_type_code': 'alumni',
        'undergraduate_category': null,
        'programs': {'name': 'Test Program'},
        'academic_terms': {'name': 'Test Term'},
        'clearance_approvals': [
          {
            'step_order': 2,
            'position_name': 'Next office',
            'status': 'not_reached',
          },
          {
            'step_order': 1,
            'position_name': 'Accountant Designate',
            'status': 'pending',
          },
        ],
      },
    ];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      queries.add(request.uri);
      request.response.headers.contentType = ContentType.json;
      final select = request.uri.queryParameters['select'] ?? '';
      // Reproduce the real API failure: two foreign keys connect these tables.
      // Widget fakes and SQL-only tests cannot detect ambiguous REST embeds.
      if (!select.contains(
        'clearance_approvals!clearance_approvals_request_id_fkey(',
      )) {
        request.response.statusCode = HttpStatus.multipleChoices;
        request.response.write(
          jsonEncode({
            'code': 'PGRST201',
            'message': 'More than one relationship was found.',
          }),
        );
      } else {
        request.response.write(jsonEncode(rows));
      }
      await request.response.close();
    });
    client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'test-public-key',
    );
    repository = SupabaseStaffRepository(client);
  });

  tearDown(() async {
    await client.dispose();
    await server.close(force: true);
  });

  test(
    'Queue uses the request_id relationship and parses all approval steps',
    () async {
      final requests = await repository.listPending(0);
      expect(queries.single.path, '/rest/v1/clearance_requests');
      expect(queries.single.queryParameters['status'], 'eq.in_progress');
      expect(
        queries.single.queryParameters['select'],
        contains('became_actionable_at'),
      );
      expect(
        queries.single.queryParameters['select'],
        isNot(contains('birthdate')),
      );
      expect(requests.single.name, 'Test Student');
      expect(requests.single.program, 'Test Program');
      expect(requests.single.position, 'Accountant Designate');
      expect(requests.single.steps.map((step) => step['step_order']), [1, 2]);
    },
  );

  test(
    'Detail uses the same explicit relationship and filters by request ID',
    () async {
      final request = await repository.loadPending('request-1');
      expect(queries.single.queryParameters['id'], 'eq.request-1');
      expect(queries.single.queryParameters['status'], 'eq.in_progress');
      expect(request!.reference, 'EVSU-ABC23456');
      expect(request.steps, hasLength(2));
    },
  );

  test(
    'An empty authorized queue stays empty and unavailable details return null',
    () async {
      rows = [];
      expect(await repository.listPending(0), isEmpty);
      expect(await repository.loadPending('unavailable'), isNull);
    },
  );
}
