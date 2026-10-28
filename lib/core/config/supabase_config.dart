import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract final class SupabaseConfig {
  static SupabaseClient? client;

  /// Allow a home screen preview before public credentials are supplied.
  static Future<String?> initialize() async {
    try {
      await dotenv.load(fileName: '.env');
      final url = dotenv.env['SUPABASE_URL']?.trim() ?? '';
      final key = dotenv.env['SUPABASE_ANON_KEY']?.trim() ?? '';
      final uri = Uri.tryParse(url);
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          key.isEmpty) {
        return 'Preview mode: add your Supabase URL and public key to .env, '
            'then restart the app.';
      }

      await Supabase.initialize(
        url: url,
        publishableKey: key,
        // One app-owned listener handles cold/warm reset links and errors.
        // Supabase must not consume a one-time code a second time.
        authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
      );
      client = Supabase.instance.client;
      return null;
    } catch (_) {
      // Raw errors can contain configuration values, so keep this message safe.
      return 'Supabase could not initialize. Check .env and your internet '
          'connection, then restart the app.';
    }
  }
}
