import 'package:supabase_flutter/supabase_flutter.dart';

class AppException implements Exception {
  const AppException(this.message);
  final String message;
}

String userMessage(Object error) {
  if (error is AppException) return error.message;
  if (error is AuthException) {
    return switch (error.code) {
      'invalid_credentials' => 'Email or password is incorrect.',
      'user_banned' => 'This account is deactivated. Contact your Admin.',
      'email_not_confirmed' => 'Your account is not ready. Contact your Admin.',
      'over_request_rate_limit' || 'over_email_send_rate_limit' =>
        'Too many attempts. Please wait a little before trying again.',
      _ =>
        'Sign-in could not be completed. Check your connection and try again.',
    };
  }
  if (error is FunctionException) {
    final details = error.details;
    if (details is Map && details['message'] is String) {
      return details['message'] as String;
    }
    if (error.status == 401) {
      return 'Your session expired. Sign out and sign in again.';
    }
    return 'The account service is unavailable. Check that the Edge Functions are deployed.';
  }
  return 'Could not connect or load the required data. Check your connection and try again.';
}
