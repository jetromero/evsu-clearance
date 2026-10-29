import 'dart:async';

import 'package:evsu_clearance/app.dart';
import 'package:evsu_clearance/core/utils/app_error.dart';
import 'package:evsu_clearance/core/widgets/status_chip.dart';
import 'package:evsu_clearance/core/widgets/app_text_field.dart';
import 'package:evsu_clearance/core/widgets/app_select_field.dart';
import 'package:evsu_clearance/student/data/student_repository.dart';
import 'package:evsu_clearance/student/domain/student_clearance.dart';
import 'package:evsu_clearance/student/presentation/request_timeline.dart';
import 'package:evsu_clearance/student/presentation/student_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

const options = StudentOptions(
  programs: [
    StudentOption('program-a', 'BSIT - Information Technology'),
    StudentOption('program-b', 'BSED - Education'),
  ],
  terms: [StudentOption('term', 'AY 2026-2027, First semester')],
  reasons: [
    StudentOption('financial', 'Financial Difficulties'),
    StudentOption('other', 'Other', requiresOther: true),
  ],
  activeTypes: {'graduating', 'undergraduate', 'alumni', 'regular_fhe'},
);

StudentRequest requestFixture({
  String status = 'in_progress',
  String? rejectionStage,
}) => StudentRequest({
  'request_id': 'request',
  'reference_code': 'EVSU-TEST-REFERENCE',
  'status': status,
  'student_type': 'undergraduate',
  'undergraduate_category': 'shiftee',
  'program': 'Information Technology',
  'academic_term': 'AY 2026-2027, First semester',
  'submitted_at': '2026-10-20T08:00:00Z',
  'registrar_verified_at':
      status == 'submitted' || rejectionStage == 'verification'
      ? null
      : '2026-10-21T08:00:00Z',
  'completed_at': status == 'completed' ? '2026-10-28T08:00:00Z' : null,
  'rejection_stage': rejectionStage,
  'rejection_remarks': status == 'rejected'
      ? 'Return your library book.'
      : null,
  'steps': [
    // Intentionally out of order: the timeline follows database step numbers.
    {
      'step_order': 2,
      'position': 'Custom School Office',
      'status': status == 'completed'
          ? 'approved'
          : status == 'rejected'
          ? 'rejected'
          : 'pending',
      'remarks': status == 'rejected' ? 'Return your library book.' : null,
      'acted_at': null,
    },
    {
      'step_order': 1,
      'position': 'Accountant Designate',
      'status': status == 'submitted' ? 'not_reached' : 'approved',
      'remarks': null,
      'acted_at': null,
    },
  ],
  'history': [
    {
      'action': 'submitted',
      'step_order': null,
      'remarks': null,
      'occurred_at': '2026-10-20T08:00:00Z',
    },
    if (status == 'rejected')
      {
        'action': 'rejected',
        'step_order': 2,
        'remarks': 'Return your library book.',
        'occurred_at': '2026-10-22T08:00:00Z',
      },
  ],
});

class FakeStudentRepository implements StudentRepository {
  StudentOptions configuredOptions = options;
  final submissions = <StudentSubmission>[];
  final lookups = <String>[];
  List<StudentRequest> requests = [requestFixture()];
  bool failOptions = false, failSubmit = false, failLookup = false;
  Completer<String>? pendingSubmit;
  @override
  Future<StudentOptions> loadOptions() async {
    if (failOptions) throw const AppException('Options unavailable.');
    return configuredOptions;
  }

  @override
  Future<String> submit(StudentSubmission submission) async {
    submissions.add(submission);
    if (failSubmit) {
      throw const AppException(
        'Submission could not be accepted. Check your details or use Check Status.',
      );
    }
    return pendingSubmit?.future ?? 'EVSU-TEST-REFERENCE';
  }

  @override
  Future<List<StudentRequest>> checkStatus(
    String studentId,
    DateTime birthdate,
  ) async {
    lookups.add('${studentId.trim()}:${dateOnly(birthdate)}');
    if (failLookup) {
      throw const AppException(
        'Too many status checks. Wait 15 minutes before trying again.',
      );
    }
    return requests;
  }
}

Future<void> open(WidgetTester tester, FakeStudentRepository repository) async {
  await tester.pumpWidget(
    ProviderScope(
      // Static skeletons do not advance retry timers like the old spinner did.
      retry: (_, _) => null,
      overrides: [studentRepositoryProvider.overrideWithValue(repository)],
      child: const ClearanceApp(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder field(String label) => find.descendant(
  of: find.byWidgetPredicate(
    (widget) => widget is AppTextField && widget.label == label,
  ),
  matching: find.byType(TextFormField),
);

Future<void> select(WidgetTester tester, String label, String value) async {
  final dropdown = find.byWidgetPredicate(
    (widget) => widget is AppSelectField && widget.label == label,
  );
  await tap(tester, dropdown);
  await tap(tester, find.text(value).last);
}

Future<void> birthdate(WidgetTester tester) async {
  final dateField = find.byType(BirthdateField);
  await tester.ensureVisible(dateField);
  final callback = tester.widget<BirthdateField>(dateField).onChanged;
  // Exercise form validation/state without coupling these tests to the SDK's
  // localized calendar UI. A separate test checks the real date-picker bounds.
  callback(DateTime(2000, 1, 2));
  await tester.pumpAndSettle();
}

Future<void> fillIdentity(WidgetTester tester) async {
  await tester.enterText(field('Student ID'), '2026-001');
  await tester.enterText(field('Full name'), 'Student Example');
  await birthdate(tester);
  await tester.enterText(field('Email'), 'student@example.invalid');
  await select(tester, 'Program', 'BSIT - Information Technology');
  await select(tester, 'Academic term', 'AY 2026-2027, First semester');
}

void main() {
  testWidgets(
    'Submission errors retain the form and pending submits cannot be repeated',
    (tester) async {
      final repository = FakeStudentRepository()..failSubmit = true;
      await open(tester, repository);
      await tap(tester, find.text("I'm a Student"));
      await select(tester, 'Student status', 'Graduated');
      await fillIdentity(tester);
      await tap(tester, find.byType(CheckboxListTile));
      await tap(tester, find.text('Submit request'));
      expect(
        find.textContaining('Submission could not be accepted.'),
        findsOneWidget,
      );
      expect(find.text('Request submitted'), findsNothing);
      repository.failSubmit = false;
      repository.pendingSubmit = Completer<String>();
      await tap(tester, find.text('Submit request'));
      expect(repository.submissions.length, 2);
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Submitting...'),
      );
      expect(button.onPressed, isNull);
      repository.pendingSubmit!.complete('EVSU-NEW-REFERENCE');
      await tester.pumpAndSettle();
      expect(find.text('EVSU-NEW-REFERENCE'), findsOneWidget);
    },
  );

  testWidgets(
    'Student form and completed timeline fit a small phone with large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final repository = FakeStudentRepository()
        ..requests = [requestFixture(status: 'completed')];
      await open(tester, repository);
      await tap(tester, find.text("I'm a Student"));
      await select(tester, 'Student status', 'Shiftee');
      await select(tester, 'Reason', 'Other');
      await tap(tester, find.byTooltip('Close'));
      expect(tester.takeException(), isNull);
      await tap(tester, find.text('Check Status').first);
      await tester.enterText(field('Student ID'), '2026-001');
      await birthdate(tester);
      await tap(tester, find.widgetWithText(FilledButton, 'Check Status'));
      await tester.ensureVisible(find.byType(QrImageView));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'Student kinds map to database flows and inactive survey fields are excluded',
    () {
      for (final kind in [
        StudentKind.graduating,
        StudentKind.graduated,
        StudentKind.returnee,
      ]) {
        final body = StudentSubmission(
          studentId: ' ab123 ',
          name: ' Name ',
          birthdate: DateTime(2000, 1, 2),
          email: 'student@example.invalid',
          programId: 'a',
          termId: 'term',
          kind: kind,
          consent: true,
          reasonId: 'stale-reason',
          destinationId: 'stale-destination',
          otherReason: 'stale-text',
        ).toRpc();
        expect(body['p_student_id'], 'AB123');
        expect(body['p_birthdate'], '2000-01-02');
        expect(
          body['p_student_type_code'],
          kind == StudentKind.graduated ? 'alumni' : kind.type,
        );
        expect(body['p_reason_id'], isNull);
        expect(body['p_destination_program_id'], isNull);
        expect(body['p_other_reason'], isNull);
      }
    },
  );

  testWidgets(
    'No-login request validates identity, birthdate and consent before submitting',
    (tester) async {
      final repository = FakeStudentRepository();
      await open(tester, repository);
      await tap(tester, find.text("I'm a Student"));
      await select(tester, 'Student status', 'Graduating');
      await tap(tester, find.text('Submit request'));
      expect(repository.submissions, isEmpty);
      expect(find.text('Choose your birthdate.'), findsOneWidget);
      expect(find.text('Your consent is required to submit.'), findsOneWidget);
      await fillIdentity(tester);
      await tap(tester, find.byType(CheckboxListTile));
      await tap(tester, find.text('Submit request'));
      expect(repository.submissions.single.kind, StudentKind.graduating);
      expect(repository.submissions.single.consent, isTrue);
      expect(find.text('Request submitted'), findsOneWidget);
      expect(find.text('EVSU-TEST-REFERENCE'), findsOneWidget);
      expect(find.text('Staff Login'), findsNothing);
    },
  );

  testWidgets(
    'Shiftee requires survey, Other explanation and different destination',
    (tester) async {
      final repository = FakeStudentRepository();
      await open(tester, repository);
      await tap(tester, find.text("I'm a Student"));
      await select(tester, 'Student status', 'Shiftee');
      await fillIdentity(tester);
      await tap(tester, find.byType(CheckboxListTile));
      await tap(tester, find.text('Submit request'));
      expect(repository.submissions, isEmpty);
      expect(find.text('Choose reason.'), findsOneWidget);
      expect(find.text('Choose destination course.'), findsOneWidget);
      await select(tester, 'Reason', 'Other');
      await tap(tester, find.text('Done'));
      expect(find.text('Please explain your reason.'), findsOneWidget);
      await tester.enterText(
        field('Other reason'),
        'Moving to a different course.',
      );
      await tap(tester, find.text('Done'));
      await select(tester, 'Destination course', 'BSED - Education');
      await tap(tester, find.text('Submit request'));
      final submission = repository.submissions.single;
      expect(submission.kind, StudentKind.shiftee);
      expect(submission.reasonId, 'other');
      expect(submission.otherReason, 'Moving to a different course.');
      expect(submission.destinationId, 'program-b');
    },
  );

  testWidgets(
    'Switching student type clears hidden survey and destination fields',
    (tester) async {
      final repository = FakeStudentRepository();
      await open(tester, repository);
      await tap(tester, find.text("I'm a Student"));
      await select(tester, 'Student status', 'Shiftee');
      await fillIdentity(tester);
      await select(tester, 'Reason', 'Other');
      await tester.enterText(field('Other reason'), 'Old reason');
      await tap(tester, find.text('Done'));
      await select(tester, 'Destination course', 'BSED - Education');
      await select(tester, 'Student status', 'Transferee');
      expect(find.text('Destination course'), findsNothing);
      expect(field('Other reason'), findsNothing);
      await select(tester, 'Reason', 'Financial Difficulties');
      await tap(tester, find.byType(CheckboxListTile));
      await tap(tester, find.text('Submit request'));
      expect(repository.submissions.single.destinationId, isNull);
      expect(repository.submissions.single.otherReason, isNull);
      expect(repository.submissions.single.reasonId, 'financial');
    },
  );

  testWidgets('FHE exemption submits no request', (tester) async {
    final repository = FakeStudentRepository();
    await open(tester, repository);
    await tap(tester, find.text("I'm a Student"));
    await select(
      tester,
      'Student status',
      'Regular non-graduating (FHE-covered)',
    );
    expect(find.textContaining('Clearance not required.'), findsOneWidget);
    expect(find.text('Submit request'), findsNothing);
    expect(repository.submissions, isEmpty);
  });

  testWidgets('Options can be retried and closed terms cannot submit', (
    tester,
  ) async {
    final repository = FakeStudentRepository()..failOptions = true;
    await open(tester, repository);
    await tap(tester, find.text("I'm a Student"));
    expect(find.text('Options unavailable.'), findsOneWidget);
    repository.failOptions = false;
    repository.configuredOptions = const StudentOptions(
      programs: [],
      terms: [],
      reasons: [],
      activeTypes: {'graduating'},
    );
    await tap(tester, find.text('Try again'));
    expect(
      find.textContaining('Requests are not available yet.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Submit request'),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets(
    'Check Status requires both credentials and clears results when credentials change',
    (tester) async {
      final repository = FakeStudentRepository();
      await open(tester, repository);
      await tap(tester, find.widgetWithText(OutlinedButton, 'Check Status'));
      await tap(tester, find.widgetWithText(FilledButton, 'Check Status'));
      expect(repository.lookups, isEmpty);
      await tester.enterText(field('Student ID'), '2026-001');
      await birthdate(tester);
      await tap(tester, find.widgetWithText(FilledButton, 'Check Status'));
      expect(repository.lookups.single, '2026-001:2000-01-02');
      expect(find.text('EVSU-TEST-REFERENCE'), findsOneWidget);
      expect(find.text('Custom School Office'), findsOneWidget);
      final topFirst = tester.getTopLeft(find.text('Accountant Designate')).dy;
      expect(
        topFirst,
        lessThan(tester.getTopLeft(find.text('Custom School Office')).dy),
      );
      await tester.enterText(field('Student ID'), 'different-id');
      await tester.pumpAndSettle();
      expect(find.text('EVSU-TEST-REFERENCE'), findsNothing);
      repository.requests = [];
      await tap(tester, find.widgetWithText(FilledButton, 'Check Status'));
      expect(
        find.textContaining('No matching requests found.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('Lookup failures do not retain private results', (tester) async {
    final repository = FakeStudentRepository()..failLookup = true;
    await open(tester, repository);
    await tap(tester, find.widgetWithText(OutlinedButton, 'Check Status'));
    await tester.enterText(field('Student ID'), '2026-001');
    await birthdate(tester);
    await tap(tester, find.widgetWithText(FilledButton, 'Check Status'));
    expect(find.textContaining('Wait 15 minutes'), findsOneWidget);
    expect(find.byType(RequestTimeline), findsNothing);
  });

  testWidgets(
    'Completed and rejected requests remain visible with dates, remarks, QR and history',
    (tester) async {
      final repository = FakeStudentRepository()
        ..requests = [
          requestFixture(status: 'completed'),
          requestFixture(status: 'rejected', rejectionStage: 'signatory'),
        ];
      await open(tester, repository);
      await tap(tester, find.widgetWithText(OutlinedButton, 'Check Status'));
      await tester.enterText(field('Student ID'), '2026-001');
      await birthdate(tester);
      await tap(tester, find.widgetWithText(FilledButton, 'Check Status'));
      expect(find.byType(RequestTimeline), findsNWidgets(2));
      expect(find.text('Completion date: 28/10/2026'), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.text('EVSU-TEST-REFERENCE'), findsNWidgets(2));
      expect(
        find.text('Reason for rejection: Return your library book.'),
        findsOneWidget,
      );
      final chips = tester
          .widgetList<StatusChip>(find.byType(StatusChip))
          .map((chip) => chip.status);
      expect(
        chips,
        containsAll([
          ClearanceStatus.approved,
          ClearanceStatus.rejected,
          ClearanceStatus.notReached,
        ]),
      );
    },
  );

  testWidgets('Birthdate picker does not allow future dates', (tester) async {
    await open(tester, FakeStudentRepository());
    await tap(tester, find.widgetWithText(OutlinedButton, 'Check Status'));
    await tap(tester, find.text('Choose date'));
    final picker = tester.widget<CalendarDatePicker>(
      find.byType(CalendarDatePicker),
    );
    expect(picker.firstDate, DateTime(1900));
    expect(picker.lastDate, DateUtils.dateOnly(DateTime.now()));
    await tap(tester, find.text('Cancel'));
  });
}
