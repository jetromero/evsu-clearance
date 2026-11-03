import 'dart:convert';

import 'package:evsu_clearance/core/config/public_supabase_settings.dart';
import 'package:flutter_test/flutter_test.dart';

String _jwt(String role) => [
  base64Url.encode(utf8.encode('{"alg":"HS256"}')).replaceAll('=', ''),
  base64Url.encode(utf8.encode(jsonEncode({'role': role}))).replaceAll('=', ''),
  'test-signature',
].join('.');

void main() {
  test('Only public Supabase key classes can configure the app', () {
    for (final key in ['sb_publishable_example', _jwt('anon')]) {
      final settings = PublicSupabaseSettings.fromValues(
        'https://example.supabase.co',
        key,
      );
      expect(settings.toDefines(), {
        'SUPABASE_URL': 'https://example.supabase.co',
        'SUPABASE_ANON_KEY': key,
      });
    }
    for (final key in [
      'sb_secret_example',
      _jwt('service_role'),
      _jwt('authenticated'),
      '',
      'not-a-key',
    ]) {
      expect(
        () => PublicSupabaseSettings.fromValues(
          'https://example.supabase.co',
          key,
        ),
        throwsFormatException,
      );
    }
  });

  test(
    'URL validation rejects credentials and non-HTTPS endpoints without leaking inputs',
    () {
      for (final url in [
        'http://example.supabase.co',
        'https://user:password@example.com',
        'https://example.com?key=private',
        'https://example.com/rest/v1',
        '',
      ]) {
        expect(
          () =>
              PublicSupabaseSettings.fromValues(url, 'sb_publishable_example'),
          throwsFormatException,
        );
      }
      try {
        PublicSupabaseSettings.fromValues(
          'https://example.com',
          _jwt('service_role'),
        );
      } on FormatException catch (error) {
        expect(error.toString(), isNot(contains(_jwt('service_role'))));
      }
    },
  );
}
