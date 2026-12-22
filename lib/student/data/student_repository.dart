import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/supabase_provider.dart';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/utils/app_error.dart';
import '../domain/student_clearance.dart';

abstract class StudentRepository {
  Future<StudentOptions> loadOptions();
  Future<String> sendOtp(
    String email, {
    String purpose = 'submit',
    String website = '',
  });
  Future<String> verifyOtp(
    String email,
    String id,
    String code, {
    String purpose = 'submit',
  });
  Future<void> findReferences(String token);
  Future<String> submit(StudentSubmission submission);
  Future<String> resubmit(String requestId, StudentSubmission submission);
  Future<List<StudentRequest>> checkStatus(String reference);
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

  // Random identifier is supplementary; server-enforced IP limits remain primary.
  static Future<String> get attachmentDeviceId => _deviceId;
  static final Future<String> _deviceId = (() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('student_lookup_device');
    if (saved != null) return saved;
    final r = Random.secure();
    final h = List.generate(32, (_) => r.nextInt(16).toRadixString(16)).join();
    final id =
        '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
    await prefs.setString('student_lookup_device', id);
    return id;
  })();

  Future<Map<String, dynamic>> _invoke(
    String name,
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await _client.functions.invoke(name, body: body);
      return Map<String, dynamic>.from(response.data as Map);
    } on FunctionException catch (error) {
      final details = error.details;
      throw AppException(
        details is Map && details['message'] is String
            ? details['message'] as String
            : 'Student services are temporarily unavailable.',
      );
    }
  }

  @override
  Future<String> sendOtp(
    String email, {
    String purpose = 'submit',
    String website = '',
  }) async {
    final data = await _invoke('student-send-otp', {
      'email': email.trim().toLowerCase(),
      'purpose': purpose,
      'website': website,
    });
    return data['verification_id'] as String;
  }

  @override
  Future<String> verifyOtp(
    String email,
    String id,
    String code, {
    String purpose = 'submit',
  }) async {
    final data = await _invoke('student-verify-otp', {
      'email': email.trim().toLowerCase(),
      'verification_id': id,
      'code': code,
      'purpose': purpose,
    });
    return data['verification_token'] as String;
  }

  @override
  Future<void> findReferences(String token) async {
    await _invoke('student-find-references', {'verification_token': token});
  }

  @override
  Future<String> submit(StudentSubmission submission) async {
    final data = await _invoke('student-submit-request', {
      'verification_token': submission.verificationToken,
      'details': submission.toDetails(),
      'website': submission.website,
    });
    return data['reference_code'] as String;
  }

  @override
  Future<String> resubmit(
    String requestId,
    StudentSubmission submission,
  ) async {
    final data = await _invoke('student-submit-request', {
      'request_id': requestId,
      'verification_token': submission.verificationToken,
      'details': submission.toDetails(),
      'website': submission.website,
    });
    return data['reference_code'] as String;
  }

  @override
  Future<List<StudentRequest>> checkStatus(String reference) async {
    try {
      final data = await _invoke('student-check-status', {
        'reference': normalizeReference(reference),
        'device_id': await _deviceId,
      });
      return (data['requests'] as List)
          .map((r) => StudentRequest(Map<String, dynamic>.from(r as Map)))
          .toList();
    } catch (_) {
      throw const AppException(
        'Unable to find this request. Check your reference number or try again later.',
      );
    }
  }
}

// New references accept arbitrary casing and omitted separators. Keep legacy
// references verbatim apart from case so previously issued codes still work.
String normalizeReference(String value) {
  final compact = value.trim().toUpperCase().replaceAll('-', '');
  if (RegExp(
    r'^EVSU[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{12}$',
  ).hasMatch(compact)) {
    final code = compact.substring(4);
    return 'EVSU-${code.substring(0, 4)}-${code.substring(4, 8)}-${code.substring(8)}';
  }
  return value.trim().toUpperCase();
}
