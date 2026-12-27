import 'package:supabase_flutter/supabase_flutter.dart';

class AppException implements Exception {
  const AppException(this.message);
  final String message;
}

String userMessage(Object error) {
  if (error is AppException) return error.message;
  if (error is AuthException) {
    return switch (error.code) {
      'invalid_credentials' => 'Incorrect email or password',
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
  if (error is PostgrestException) {
    // Only known workflow messages are safe to display. Never expose arbitrary
    // SQL errors, schema names, constraints or provider details to a student.
    const workflowMessages = {
      'Resolve every open hold first.',
      'Resolve every open hold before final confirmation. No QR can be issued.',
      'This request has changed. Refresh before voiding it.',
      'The request status changed. Refresh before continuing.',
      'Voided requests are read-only.',
      'This hold is already resolved.',
      'Only the creator, Registrar or Admin can resolve this hold.',
    };
    if (workflowMessages.contains(error.message)) return error.message;
    if (error.message == 'Action unavailable.' ||
        error.message == 'Request step changed.' ||
        error.message == 'Request status changed.') {
      return 'This action is no longer available. Refresh the request.';
    }
  }
  return 'Could not connect or load the required data. Check your connection and try again.';
}
