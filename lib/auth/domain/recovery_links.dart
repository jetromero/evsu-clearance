import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../../core/config/public_site.dart';

/// Keep this identical to the Edge Function redirect and native URL registration.
const passwordResetRedirect = 'ph.edu.evsu.clearance://auth/reset-password';

String passwordResetRedirectFor({
  String publicSiteUrl = PublicSite.configuredUrl,
}) => PublicSite.passwordResetUrl(publicSiteUrl);

bool isPasswordResetLink(Uri uri) =>
    (uri.scheme == 'ph.edu.evsu.clearance' &&
        uri.host == 'auth' &&
        uri.path == '/reset-password' &&
        !uri.hasPort &&
        uri.userInfo.isEmpty) ||
    (kIsWeb && isBrowserPasswordResetLink(uri, Uri.base));

bool isBrowserPasswordResetLink(Uri uri, Uri baseUri) {
  if ((uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.origin != baseUri.origin ||
      uri.userInfo.isNotEmpty) {
    return false;
  }
  if (uri.path == '/auth/reset-password') return true;
  // Dashboard invites may use Auth's Site URL. Accept only an Auth callback
  // there; the SDK and server still validate the session and recovery authority.
  try {
    final fragment = Uri.splitQueryString(uri.fragment);
    return (uri.path == '/' || uri.path.isEmpty) &&
        (fragment.containsKey('error') ||
            ((fragment['type'] == 'invite' || fragment['type'] == 'recovery') &&
                fragment.containsKey('access_token') &&
                fragment.containsKey('refresh_token')));
  } on FormatException {
    return false;
  }
}

/// A normal refresh of the reset page restores its session, not an empty link.
bool hasAuthCallback(Uri uri) {
  try {
    final parameters = {
      ...uri.queryParameters,
      ...Uri.splitQueryString(uri.fragment),
    };
    return [
      'code',
      'token_hash',
      'access_token',
      'error',
      'error_code',
    ].any(parameters.containsKey);
  } on FormatException {
    return false;
  }
}

/// A routing hint for restored sessions, not an authorization check.
/// The Edge Function validates the JWT with Auth before trusting these claims.
bool isRecoveryAccessToken(String? token) {
  if (token == null) return false;
  try {
    final parts = token.split('.');
    if (parts.length != 3) return false;
    final claims = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    final methods = claims is Map ? claims['amr'] : null;
    return methods is List &&
        methods.any((entry) {
          final method = entry is Map ? entry['method'] : entry;
          return method == 'recovery' || method == 'invite';
        });
  } catch (_) {
    return false;
  }
}
