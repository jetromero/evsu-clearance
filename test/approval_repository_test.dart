import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:evsu_clearance/core/data/approval_repository.dart';

void main() {
  test('PIN email requires an explicit sent acknowledgement', () async {
    Object response = <String, dynamic>{};
    final client = SupabaseClient(
      'https://example.invalid',
      'public-test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        expect(request.url.path, '/functions/v1/request-approval-pin');
        expect(jsonDecode(request.body), {
          'request_id': 'r',
          'action': 'release',
        });
        return http.Response(
          jsonEncode(response),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);
    final repo = SupabaseApprovalRepository(client);
    for (final body in [
      <String, dynamic>{},
      {'sent': false},
      {'error': 'provider failed'},
      'unexpected',
    ]) {
      response = body;
      await expectLater(
        repo.sendPin('r', 'release'),
        throwsA(isA<Exception>()),
      );
    }
    response = {'sent': true, 'expires_in': 600};
    await repo.sendPin('r', 'release');
  });
}
