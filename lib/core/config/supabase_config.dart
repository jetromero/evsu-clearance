import 'package:supabase_flutter/supabase_flutter.dart';

import 'public_supabase_settings.dart';
import 'public_site.dart';

abstract final class SupabaseConfig {
  static SupabaseClient? client;

  /// Allow a home screen preview before public credentials are supplied.
  static Future<String?> initialize() async {
    try {
      PublicSite.parse(PublicSite.configuredUrl);
      // Only these public values enter the compiled app. The source .env file
      // is no longer a Flutter asset and cannot bring extra secrets with it.
      final settings = PublicSupabaseSettings.fromValues(
        const String.fromEnvironment('SUPABASE_URL'),
        const String.fromEnvironment('SUPABASE_ANON_KEY'),
      );

      await Supabase.initialize(
        url: settings.url,
        publishableKey: settings.key,
        // One app-owned listener handles cold/warm reset links and errors.
        // Supabase must not consume a one-time code a second time.
        authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
      );
      client = Supabase.instance.client;
      return null;
    } on FormatException {
      return 'Student services are not configured. Contact the school administrator.';
    } catch (_) {
      // Raw errors can contain configuration values, so keep this message safe.
      return 'Student services could not start. Check your internet connection '
          'and restart the app.';
    }
  }
}
