import '../../core/widgets/status_chip.dart';

enum StudentKind {
  graduating('Graduating', 'graduating'),
  graduated('Graduated', 'alumni'),
  returnee('Undergrad - Returnee', 'undergraduate', 'returnee'),
  shiftee('Shiftee', 'undergraduate', 'shiftee'),
  transferee('Transferee', 'undergraduate', 'transferee'),
  exempt('Regular non-graduating (FHE-covered)', 'regular_fhe');

  const StudentKind(this.label, this.type, [this.category]);
  final String label;
  final String type;
  final String? category;
  bool get needsSurvey => this == shiftee || this == transferee;
}

class StudentOption {
  const StudentOption(this.id, this.label, {this.requiresOther = false});
  final String id;
  final String label;
  final bool requiresOther;
}

class StudentOptions {
  const StudentOptions({
    required this.programs,
    required this.terms,
    required this.reasons,
    required this.activeTypes,
  });
  final List<StudentOption> programs;
  final List<StudentOption> terms;
  final List<StudentOption> reasons;
  final Set<String> activeTypes;
}

// These values remain in memory; birthdates never go into navigation URLs.
class StudentSubmission {
  const StudentSubmission({
    required this.studentId,
    required this.name,
    required this.birthdate,
    required this.email,
    required this.programId,
    required this.termId,
    required this.kind,
    required this.consent,
    this.reasonId,
    this.otherReason,
    this.destinationId,
  });
  final String studentId, name, email, programId, termId;
  final DateTime birthdate;
  final StudentKind kind;
  final bool consent;
  final String? reasonId, otherReason, destinationId;

  Map<String, dynamic> toRpc({String? pushToken}) => {
    'p_student_id': studentId.trim().toUpperCase(),
    'p_student_name': name.trim(),
    'p_birthdate': dateOnly(birthdate),
    'p_email': email.trim(),
    'p_program_id': programId,
    'p_academic_term_id': termId,
    'p_student_type_code': kind.type,
    'p_undergraduate_category': kind.category,
    'p_privacy_consent': consent,
    'p_privacy_notice_version': 'student-v2',
    'p_device_push_token': pushToken,
    'p_reason_id': kind.needsSurvey ? reasonId : null,
    'p_other_reason': kind.needsSurvey ? otherReason : null,
    'p_destination_program_id': kind == StudentKind.shiftee
        ? destinationId
        : null,
  };
}

String dateOnly(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

String displayDate(String? value) {
  final date = DateTime.tryParse(value ?? '')?.toLocal();
  if (date == null) return '';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${months[date.month - 1]} ${date.day}, ${date.year}';
}

ClearanceStatus stepStatus(String status) => switch (status) {
  'approved' => ClearanceStatus.approved,
  'pending' => ClearanceStatus.pending,
  'rejected' => ClearanceStatus.rejected,
  _ => ClearanceStatus.notReached,
};

class StudentRequest {
  StudentRequest(this.data);
  final Map<String, dynamic> data;
  String get id => data['request_id'] as String;
  String get reference => data['reference_code'] as String;
  String get status => data['status'] as String;
  String get program => data['program'] as String;
  String get term => data['academic_term'] as String;
  String? get rejection => data['rejection_remarks'] as String?;
  String? get completedAt => data['completed_at'] as String?;
  List<Map<String, dynamic>> get steps =>
      (data['steps'] as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList()
        ..sort(
          (a, b) => (a['step_order'] as int).compareTo(b['step_order'] as int),
        );
  List<Map<String, dynamic>> get history => (data['history'] as List)
      .map((row) => Map<String, dynamic>.from(row as Map))
      .toList();
  String get statusLabel => switch (status) {
    'submitted' => 'Awaiting Registrar verification',
    'in_progress' => 'Clearance in progress',
    'awaiting_final_confirmation' => 'Awaiting Registrar final confirmation',
    'completed' => 'Completed',
    'rejected' => 'Rejected',
    _ => 'Status unavailable',
  };
}

// Passed in memory only: never put student credentials into a route URL.
class StudentResubmission {
  const StudentResubmission(this.request, this.studentId, this.birthdate);
  final StudentRequest request;
  final String studentId;
  final DateTime birthdate;
}
