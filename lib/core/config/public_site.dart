/// The same PUBLIC_SITE_URL configures Flutter, Edge Functions and Auth.
/// Never infer an email destination from an embedded browser or request header.
abstract final class PublicSite {
  static const configuredUrl = String.fromEnvironment('PUBLIC_SITE_URL');

  static Uri parse(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        !(uri.scheme == 'https' ||
            (uri.scheme == 'http' &&
                const ['localhost', '127.0.0.1', '::1'].contains(uri.host))) ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const FormatException(
        'Set PUBLIC_SITE_URL to the public site origin.',
      );
    }
    return Uri.parse(uri.origin);
  }

  static String passwordResetUrl([String value = configuredUrl]) =>
      parse(value).resolve('/auth/reset-password').toString();
}
