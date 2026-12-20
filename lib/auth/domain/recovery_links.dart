import 'dart:convert';
import 'package:flutter/foundation.dart';

/// Keep this identical to the Edge Function redirect and native URL registration.
const passwordResetRedirect = 'ph.edu.evsu.clearance://auth/reset-password';

String passwordResetRedirectFor({required bool isWeb, required Uri baseUri}) =>
    isWeb
    ? baseUri.resolve('/auth/reset-password').toString()
    : passwordResetRedirect;

bool isPasswordResetLink(Uri uri) =>
    (uri.scheme == 'ph.edu.evsu.clearance' &&
        uri.host == 'auth' &&
        uri.path == '/reset-password' &&
        !uri.hasPort &&
        uri.userInfo.isEmpty) ||
    (kIsWeb && isBrowserPasswordResetLink(uri, Uri.base));

bool isBrowserPasswordResetLink(Uri uri, Uri baseUri) =>
    (uri.scheme == 'http' || uri.scheme == 'https') &&
    uri.origin == baseUri.origin &&
    uri.path == '/auth/reset-password' &&
    uri.userInfo.isEmpty;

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
