import 'dart:convert';
import 'dart:io';

import 'package:evsu_clearance/admin/data/admin_repository.dart';
import 'package:evsu_clearance/core/utils/app_error.dart';
import 'package:evsu_clearance/student/data/student_repository.dart';
import 'package:evsu_clearance/student/domain/student_clearance.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late HttpServer server;
  late SupabaseClient client;
  late String path;
  late Map<String, dynamic> body;
  Object? response;
  var status = 200;

  setUp(() async {
    status = 200;
    response = {'accepted': true, 'reference_code': 'EVSU-ABC23456'};
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      path = request.uri.path;
      body =
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
      request.response.headers.contentType = ContentType.json;
      request.response.statusCode = status;
      request.response.write(jsonEncode(response));
      await request.response.close();
    });
    client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'test-public-key',
    );
  });

  tearDown(() async {
    await client.dispose();
    await server.close(force: true);
  });

  StudentSubmission submission(StudentKind kind) => StudentSubmission(
    studentId: ' 2026-abc ',
    name: ' Corrected Student ',
    verificationToken: 'verified-token',
    email: 'student@example.invalid',
    programId: 'fixed-origin',
    termId: 'closed-term',
    kind: kind,
    consent: true,
    reasonId: 'other',
    otherReason: 'Correction',
    destinationId: 'destination',
  );

  for (final kind in [
    StudentKind.graduated,
    StudentKind.shiftee,
    StudentKind.transferee,
  ]) {
    test(
      'Resubmission for ${kind.name} sends credentials and corrections without replacing the saved routing',
      () async {
        final repo = SupabaseStudentRepository(client, pushToken: 'test-token');
        expect(
          await repo.resubmit('existing-request', submission(kind)),
          'EVSU-ABC23456',
        );
        expect(path, '/functions/v1/student-submit-request');
        expect(body['request_id'], 'existing-request');
        expect(body['details']['student_id'], '2026-ABC');
        expect(body['verification_token'], 'verified-token');
        expect(body['details']['student_name'], 'Corrected Student');
        expect(body['details']['privacy_consent'], true);
        expect(body['details']['reason_id'], kind.needsSurvey ? 'other' : null);
        expect(
          body['details']['destination_program_id'],
          kind == StudentKind.shiftee ? 'destination' : null,
        );
        for (final key in [
          'p_program_id',
          'p_academic_term_id',
          'p_student_type_code',
          'p_undergraduate_category',
        ]) {
          expect(body.containsKey(key), false);
        }
      },
    );
  }

  test(
    'An unavailable or already resumed request never produces a success receipt',
    () async {
      status = 400;
      response = {'message': 'Request unavailable.'};
      await expectLater(
        SupabaseStudentRepository(
          client,
          pushToken: 'test-token',
        ).resubmit('request', submission(StudentKind.graduated)),
        throwsA(isA<AppException>()),
      );
    },
  );

  test(
    'Reassignment uses the restricted RPC and presents server validation safely',
    () async {
      response = null;
      final repo = SupabaseAdminRepository(client);
      await repo.reassignPosition('head', 'replacement', 'department');
      expect(path, '/rest/v1/rpc/reassign_position');
      expect(body, {
        'p_position_id': 'head',
        'p_staff_id': 'replacement',
        'p_department_id': 'department',
      });
      status = 400;
      response = {
        'code': 'P0001',
        'message':
            'Choose an active signatory who has finished password setup.',
      };
      await expectLater(
        repo.reassignPosition('head', 'inactive', 'department'),
        throwsA(
          isA<AppException>().having(
            (e) => e.message,
            'message',
            contains('password setup'),
          ),
        ),
      );
    },
  );
}
