import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:evsu_clearance/core/theme/app_theme.dart';
import 'package:evsu_clearance/core/widgets/terms_consent_row.dart';
import 'package:evsu_clearance/student/domain/student_clearance.dart';
import 'package:evsu_clearance/student/data/request_choices.dart';
import 'package:evsu_clearance/requests/data/request_list_repository.dart';

void main() {
  test(
    'Submission sends document IDs, purpose and the accepted published version',
    () {
      final data = const StudentSubmission(
        studentId: '123',
        name: 'Student',
        verificationToken: 'verified',
        email: 'student@example.invalid',
        programId: 'program',
        termId: 'term',
        kind: StudentKind.graduating,
        consent: true,
        documentTypeIds: ['doc-a', 'doc-b'],
        purposeId: 'other',
        purposeOtherText: 'School application',
        consentVersion: 'v3',
      ).toDetails();
      expect(data['document_type_ids'], ['doc-a', 'doc-b']);
      expect(data['purpose_id'], 'other');
      expect(data['purpose_other_text'], 'School application');
      expect(data['terms_version'], 'v3');
      expect(data['privacy_notice_version'], 'v3');
    },
  );
  test(
    'Historical labels and Other text appear in rectangular CSV with quoting',
    () {
      final data = <String, dynamic>{
        'reference_code': 'EVSU-ABCD-EFGH-JKLM',
        'student_name': 'Student',
        'status': 'submitted',
        'documents': [
          {'label': 'Certificate, original'},
          {'label': 'TOR'},
        ],
        'purpose_label': 'Other',
        'purpose_other_text': 'A "quoted" purpose',
      };
      expect(requestedDocuments(data), 'Certificate, original; TOR');
      expect(requestedPurpose(data), 'Other: A "quoted" purpose');
      final csv = requestsCsv('Term', [RequestListRow(data)]);
      expect(csv, contains('Documents requested'));
      expect(csv, contains('"Certificate, original; TOR"'));
      expect(csv, contains('A ""quoted"" purpose'));
      expect(requestedDocuments({}), '');
    },
  );
  testWidgets('Terms require consent and open the versioned text', (
    tester,
  ) async {
    final form = GlobalKey<FormState>();
    var accepted = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Form(
              key: form,
              child: TermsConsentRow(
                accepted: accepted,
                version: 'v3',
                terms: 'The QR is non-transferable.',
                onChanged: (value) => setState(() => accepted = value),
              ),
            ),
          ),
        ),
      ),
    );
    expect(form.currentState!.validate(), false);
    await tester.tap(find.text('Read terms'));
    await tester.pumpAndSettle();
    expect(find.text('Terms and conditions (v3)'), findsOneWidget);
    expect(find.text('The QR is non-transferable.'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    expect(form.currentState!.validate(), true);
  });
}
