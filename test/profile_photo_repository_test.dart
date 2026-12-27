import 'dart:convert';
import 'dart:typed_data';

import 'package:evsu_clearance/profile/data/photo_diagnostics.dart';
import 'package:evsu_clearance/profile/data/profile_photo_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const owner = '11111111-1111-4111-8111-111111111111';
  late SupabaseClient client;
  late List<http.Request> calls;
  String? failStage;

  setUp(() async {
    calls = [];
    failStage = null;
    String segment(Object value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    // Synthetic session for a mock HTTP server; never a real credential.
    final token =
        '${segment({'alg': 'HS256', 'typ': 'JWT'})}.'
        '${segment({'sub': owner, 'exp': 4102444800})}.synthetic';
    client = SupabaseClient(
      'https://example.invalid',
      'public-test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        calls.add(request);
        final path = request.url.path;
        Object? body;
        var status = 200;
        if (path == '/auth/v1/token') {
          body = {
            'access_token': token,
            'refresh_token': 'synthetic-refresh',
            'token_type': 'bearer',
            'expires_in': 3600,
            'user': {
              'id': owner,
              'aud': 'authenticated',
              'created_at': '2026-01-01T00:00:00Z',
              'app_metadata': <String, dynamic>{},
              'user_metadata': <String, dynamic>{},
            },
          };
        } else if (path.startsWith('/storage/v1/object/sign/')) {
          if (failStage == 'signed_url') {
            status = 403;
            body = {'message': 'Access denied', 'statusCode': '403'};
          } else {
            body = {
              'signedURL':
                  '/object/sign/staff-photos/$owner/123.jpg?token=synthetic',
            };
          }
        } else if (path.startsWith('/storage/v1/object/staff-photos/')) {
          if (failStage == 'upload') {
            status = 403;
            body = {
              'message': 'new row violates row-level security',
              'statusCode': '403',
            };
          } else {
            body = {'Key': path.substring('/storage/v1/object/'.length)};
          }
        } else if (path == '/rest/v1/rpc/set_own_profile_photo') {
          if (failStage == 'save_path') {
            status = 404;
            body = {
              'message': 'Missing set_own_profile_photo',
              'code': 'PGRST202',
            };
          } else {
            status = 204;
          }
        } else {
          throw StateError('Unexpected photo HTTP request: $path');
        }
        return http.Response(
          body == null ? '' : jsonEncode(body),
          status,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    await client.auth.signInWithPassword(
      email: 'test@example.invalid',
      password: 'synthetic',
    );
    calls.clear();
  });
  tearDown(() => client.dispose());

  test(
    'Binary upload saves only own path; signed URL lasts five minutes',
    () async {
      final repo = SupabaseProfilePhotoRepository(client);
      try {
        await repo.upload(owner, Uint8List.fromList([255, 216, 255, 217]));
      } on PhotoFailure catch (error) {
        fail('Mock ${error.stage}: ${error.cause}');
      }
      expect(calls.length, 2);
      final uploaded = calls[0].url.path.split('/staff-photos/').last;
      expect(uploaded, matches('^$owner/[0-9]+\\.jpg\$'));
      expect(jsonDecode(calls[1].body), {'p_path': uploaded});
      expect(calls[0].headers['authorization'], startsWith('Bearer '));
      final url = await repo.signedUrl(uploaded);
      expect(
        url,
        startsWith('https://example.invalid/storage/v1/object/sign/'),
      );
      expect(jsonDecode(calls.last.body), containsPair('expiresIn', 300));
    },
  );

  test(
    'Upload rejection cannot update the profile; failure keeps HTTP status',
    () async {
      failStage = 'upload';
      await expectLater(
        SupabaseProfilePhotoRepository(client).upload(owner, Uint8List(4)),
        throwsA(
          isA<PhotoFailure>()
              .having((e) => e.stage, 'stage', 'upload')
              .having(
                (e) => photoDiagnostic(e, 'pick')['p_http_status'],
                'status',
                403,
              ),
        ),
      );
      expect(calls.length, 1);
    },
  );

  test(
    'Missing save RPC and signed URL denial retain their separate stages',
    () async {
      final repo = SupabaseProfilePhotoRepository(client);
      failStage = 'save_path';
      await expectLater(
        repo.upload(owner, Uint8List(4)),
        throwsA(
          isA<PhotoFailure>().having((e) => e.stage, 'stage', 'save_path'),
        ),
      );
      failStage = 'signed_url';
      await expectLater(
        repo.signedUrl('$owner/123.jpg'),
        throwsA(
          isA<PhotoFailure>().having((e) => e.stage, 'stage', 'signed_url'),
        ),
      );
    },
  );
}
