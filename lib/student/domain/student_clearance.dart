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

// Verification tokens remain in memory, never navigation URLs or local storage.
class StudentSubmission {
  const StudentSubmission({
    required this.studentId,
    required this.name,
    required this.verificationToken,
    this.website = '',
    required this.email,
    required this.programId,
    required this.termId,
    required this.kind,
    required this.consent,
    this.documentTypeIds = const [],
    this.purposeId,
    this.purposeOtherText,
    this.consentVersion,
    this.reasonId,
    this.otherReason,
    this.destinationId,
  });
  final String studentId, name, email, programId, termId;
  final String verificationToken, website;
  final StudentKind kind;
  final bool consent;
  final String? reasonId, otherReason, destinationId;
  final List<String> documentTypeIds;
  final String? purposeId, purposeOtherText, consentVersion;

  Map<String, dynamic> toDetails() => {
    'student_id': studentId.trim().toUpperCase(),
    'student_name': name.trim(),
    'program_id': programId,
    'academic_term_id': termId,
    'student_type_code': kind.type,
    'undergraduate_category': kind.category,
    'privacy_consent': consent,
    'privacy_notice_version': consentVersion ?? 'student-v2',
    'terms_version': consentVersion,
    'document_type_ids': documentTypeIds,
    'purpose_id': purposeId,
    'purpose_other_text': purposeOtherText,
    'reason_id': kind.needsSurvey ? reasonId : null,
    'other_reason': kind.needsSurvey ? otherReason : null,
    'destination_program_id': kind == StudentKind.shiftee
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
    'completed' => data['released'] == true ? 'Released' : 'Completed',
    'rejected' => 'Rejected',
    'voided' => 'Voided',
    _ => 'Status unavailable',
  };
}

// Passed in memory only: never put student credentials into a route URL.
class StudentResubmission {
  const StudentResubmission(this.request);
  final StudentRequest request;
}
