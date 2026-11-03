import 'dart:convert';

/// Public settings are extractable from an APK. Reject privileged keys before
/// building and before initializing the client; authorization still uses RLS.
class PublicSupabaseSettings {
  const PublicSupabaseSettings._(this.url, this.key);

  final String url;
  final String key;

  factory PublicSupabaseSettings.fromValues(String url, String key) {
    url = url.trim();
    key = key.trim();
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const FormatException('Supply a valid HTTPS Supabase project URL.');
    }
    if (!_isPublicKey(key)) {
      throw const FormatException(
        'Use a Supabase publishable key or legacy anon key. '
        'Secret, service-role and user keys must never be shipped.',
      );
    }
    return PublicSupabaseSettings._(url, key);
  }

  static bool _isPublicKey(String key) {
    if (RegExp(r'^sb_publishable_[A-Za-z0-9_-]+$').hasMatch(key)) return true;
    try {
      final parts = key.split('.');
      if (parts.length != 3 || parts.any((part) => part.isEmpty)) return false;
      final claims = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      // This checks the key's intended class, not its cryptographic validity.
      // Supabase itself verifies credentials on each network request.
      return claims is Map && claims['role'] == 'anon';
    } catch (_) {
      return false;
    }
  }

  Map<String, String> toDefines() => {
    'SUPABASE_URL': url,
    'SUPABASE_ANON_KEY': key,
  };
}
