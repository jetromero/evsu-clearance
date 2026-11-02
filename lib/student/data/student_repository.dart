import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/supabase_provider.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/utils/app_error.dart';
import '../domain/student_clearance.dart';

abstract class StudentRepository {
  Future<StudentOptions> loadOptions();
  Future<String> submit(StudentSubmission submission);
  Future<String> resubmit(String requestId, StudentSubmission submission);
  Future<List<StudentRequest>> checkStatus(
    String studentId,
    DateTime birthdate,
  );
}

final studentRepositoryProvider = Provider<StudentRepository>(
  (ref) => SupabaseStudentRepository(
    ref.watch(supabaseClientProvider),
    pushToken: ref.watch(studentPushTokenProvider),
  ),
);
final studentOptionsProvider = FutureProvider.autoDispose<StudentOptions>(
  (ref) => ref.watch(studentRepositoryProvider).loadOptions(),
);

// Tests may override this; production requests obtain the current Firebase token.
final studentPushTokenProvider = Provider<String?>((ref) => null);

class SupabaseStudentRepository implements StudentRepository {
  SupabaseStudentRepository(this.client, {this.pushToken});
  final SupabaseClient? client;
  final String? pushToken;
  SupabaseClient get _client =>
      client ??
      (throw const AppException(
        'Student services are unavailable until Supabase is configured.',
      ));

  @override
  Future<StudentOptions> loadOptions() async {
    // Only public dropdown data is read directly. Student records use RPCs only.
    final rows = await Future.wait([
      _client
          .from('programs')
          .select('id,code,name,departments!inner(is_active)')
          .eq('is_active', true)
          .eq('departments.is_active', true)
          .order('name'),
      _client
          .from('academic_terms')
          .select('id,name')
          .eq('accepts_requests', true)
          .order('starts_on', ascending: false),
      _client
          .from('reasons')
          .select('id,label,requires_other_text')
          .eq('is_active', true)
          .order('display_order'),
      _client.from('student_types').select('code').eq('is_active', true),
    ]);
    return StudentOptions(
      programs: rows[0]
          .map(
            (r) =>
                StudentOption(r['id'] as String, '${r['code']} - ${r['name']}'),
          )
          .toList(),
      terms: rows[1]
          .map((r) => StudentOption(r['id'] as String, r['name'] as String))
          .toList(),
      reasons: rows[2]
          .map(
            (r) => StudentOption(
              r['id'] as String,
              r['label'] as String,
              requiresOther: r['requires_other_text'] == true,
            ),
          )
          .toList(),
      activeTypes: rows[3].map((r) => r['code'] as String).toSet(),
    );
  }

  @override
  Future<String> submit(StudentSubmission submission) async {
    try {
      final token =
          pushToken ?? await NotificationService.instance.requestToken();
      final result = await _client.rpc(
        'submit_clearance_request',
        params: submission.toRpc(pushToken: token),
      );
      if (result is Map && result['reference_code'] is String) {
        await NotificationService.instance.rememberStudent(
          submission.studentId,
          dateOnly(submission.birthdate),
        );
        return result['reference_code'] as String;
      }
      throw const AppException(
        'Submission was not confirmed. Use Check Status before trying again.',
      );
    } on PostgrestException catch (error) {
      if (error.code == 'P0001') {
        // Database validation messages are deliberately safe for students.
        throw AppException(error.message);
      }
      throw const AppException(
        'Submission could not be confirmed. Check your details or use Check Status before trying again.',
      );
    }
  }

  @override
  Future<String> resubmit(
    String requestId,
    StudentSubmission submission,
  ) async {
    try {
      final token =
          pushToken ?? await NotificationService.instance.requestToken();
      final params = submission.toRpc(pushToken: token)
        ..remove('p_program_id')
        ..remove('p_academic_term_id')
        ..remove('p_student_type_code')
        ..remove('p_undergraduate_category')
        ..['p_request_id'] = requestId;
      final result = await _client.rpc(
        'resubmit_clearance_request',
        params: params,
      );
      if (result is Map &&
          result['accepted'] == true &&
          result['reference_code'] is String) {
        await NotificationService.instance.rememberStudent(
          submission.studentId,
          dateOnly(submission.birthdate),
        );
        return result['reference_code'] as String;
      }
      throw const AppException(
        'This request cannot be resubmitted right now. Return to Check Status and refresh before trying again.',
      );
    } on PostgrestException catch (error) {
      throw AppException(
        error.code == 'P0001'
            ? error.message
            : 'Resubmission could not be confirmed. Check Status before trying again.',
      );
    }
  }

  @override
  Future<List<StudentRequest>> checkStatus(
    String studentId,
    DateTime birthdate,
  ) async {
    final result = await _client.rpc(
      'get_student_clearance_history',
      params: {
        'p_student_id': studentId.trim().toUpperCase(),
        'p_birthdate': dateOnly(birthdate),
      },
    );
    if (result is! Map || result['requests'] is! List) {
      throw const AppException('Status could not be loaded. Please try again.');
    }
    if (result['temporarily_unavailable'] == true) {
      throw const AppException(
        'Too many status checks. Wait 15 minutes before trying again.',
      );
    }
    if ((result['requests'] as List).isNotEmpty) {
      await NotificationService.instance.rememberStudent(
        studentId,
        dateOnly(birthdate),
      );
    }
    return (result['requests'] as List)
        .map((r) => StudentRequest(Map<String, dynamic>.from(r as Map)))
        .toList();
  }
}
