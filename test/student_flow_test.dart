import 'package:evsu_clearance/student/data/request_choices.dart';
import 'dart:async';
import 'package:evsu_clearance/student/presentation/email_verification.dart';

import 'package:evsu_clearance/app.dart';
import 'package:evsu_clearance/core/utils/app_error.dart';
import 'package:evsu_clearance/core/widgets/app_card.dart';
import 'package:evsu_clearance/core/widgets/loading_skeleton.dart';
import 'package:evsu_clearance/core/network/offline_provider.dart';
import 'package:flutter/services.dart';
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
  String reference = 'EVSU-7K3M9Q2X',
  String? rejectionStage,
}) => StudentRequest({
  'request_id': 'request',
  'reference_code': reference,
  'status': status,
  'student_type': 'undergraduate',
  'undergraduate_category': 'shiftee',
  'program_id': 'program-a',
  'program': 'Information Technology',
  'academic_term': 'AY 2026-2027, First semester',
  'submitted_at': '2026-10-20T08:00:00Z',
  'registrar_verified_at':
      status == 'submitted' || rejectionStage == 'verification'
      ? null
      : '2026-10-21T08:00:00Z',
  'completed_at': status == 'completed' ? '2026-10-28T08:00:00Z' : null,
  'qr_eligible': status == 'completed',
  'qr_content': status == 'completed' ? reference : null,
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
  @override
  Future<String> sendOtp(
    String email, {
    String purpose = 'submit',
    String website = '',
  }) async => 'challenge';
  @override
  Future<String> verifyOtp(
    String email,
    String id,
    String code, {
    String purpose = 'submit',
  }) async => 'verified-token';
  @override
  Future<void> findReferences(String token) async {}
  StudentOptions configuredOptions = options;
  final resubmissions = <StudentSubmission>[];
  String? resubmittedId;
  @override
  Future<String> resubmit(
    String requestId,
    StudentSubmission submission,
  ) async {
    if (failSubmit) throw const AppException('Resubmission unavailable.');
    resubmittedId = requestId;
    resubmissions.add(submission);
    return 'EVSU-7K3M9Q2X';
  }

  final submissions = <StudentSubmission>[];
  final lookups = <String>[];
  List<StudentRequest> requests = [requestFixture()];
  bool failOptions = false, failSubmit = false, failLookup = false;
  Completer<String>? pendingSubmit;
  Completer<List<StudentRequest>>? pendingLookup;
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
    return pendingSubmit?.future ?? 'EVSU-7K3M9Q2X';
  }

  @override
  Future<List<StudentRequest>> checkStatus(String studentId) async {
    lookups.add(studentId.trim());
    if (failLookup) {
      throw const AppException(
        'Too many status checks. Wait 15 minutes before trying again.',
      );
    }
    return pendingLookup?.future ?? requests;
  }
}

Future<void> open(
  WidgetTester tester,
  FakeStudentRepository repository, {
  Stream<bool>? connection,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      // Static skeletons do not advance retry timers like the old spinner did.
      retry: (_, _) => null,
      overrides: [
        studentRepositoryProvider.overrideWithValue(repository),
        requestChoicesProvider.overrideWith(
          (ref) async => RequestChoices(
            [
              {'id': 'doc', 'label': 'TOR'},
            ],
            [
              {
                'id': 'purpose',
                'label': 'Employment',
                'requires_other_text': false,
              },
            ],
            'v1',
            'Non-transferable clearance and QR.',
            'Academic standing information is processed.',
          ),
        ),
        offlineProvider.overrideWith(
          (ref) => connection ?? Stream.value(false),
        ),
      ],
      child: const ClearanceApp(),
    ),
  );
  await tester.pumpAndSettle();
  addTearDown(() async => tester.pumpWidget(const SizedBox()));
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder field(String label) => find.descendant(
  of: find.byWidgetPredicate(
    (widget) =>
        widget is AppTextField &&
        (widget.label == label ||
            (label == 'Student ID' && widget.label == 'Reference number')),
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

Future<void> verifyEmail(WidgetTester tester) async {
  await tap(tester, find.text('Send code'));
  await tester.enterText(
    find
        .descendant(of: find.byType(OtpField), matching: find.byType(TextField))
        .first,
    '123456',
  );
  await tester.pumpAndSettle();
}

Future<void> fillIdentity(WidgetTester tester) async {
  await tester.enterText(field('Student ID'), '2026-001');
  await tester.enterText(field('Full name'), 'Student Example');

  await tester.enterText(field('Email'), 'student@example.invalid');
  await verifyEmail(tester);
  await select(tester, 'Program', 'BSIT - Information Technology');
  await select(tester, 'Academic term', 'AY 2026-2027, First semester');
}

void main() {
  for (final emptyOptions in [true, false]) {
    testWidgets(
      'Form waits for all lists and retries choices failure (empty=$emptyOptions)',
      (tester) async {
        final pendingOptions = Completer<StudentOptions>();
        final pendingChoices = Completer<RequestChoices>();
        final loadedOptions = emptyOptions
            ? const StudentOptions(
                programs: [],
                terms: [],
                reasons: [],
                activeTypes: {'graduating'},
              )
            : options;
        var retry = false;
        var optionLoads = 0;
        await tester.pumpWidget(
          ProviderScope(
            retry: (_, _) => null,
            overrides: [
              studentOptionsProvider.overrideWith((ref) {
                optionLoads++;
                return retry
                    ? Future.value(loadedOptions)
                    : pendingOptions.future;
              }),
              requestChoicesProvider.overrideWith(
                (ref) => retry
                    ? Future.value(
                        RequestChoices([], [], 'v1', 'Terms', 'Privacy'),
                      )
                    : pendingChoices.future,
              ),
              offlineProvider.overrideWith((ref) => Stream.value(false)),
            ],
            child: const ClearanceApp(),
          ),
        );
        await tester.pumpAndSettle();
        await tap(tester, find.text('Request clearance'));
        expect(find.byType(LoadingSkeleton), findsOneWidget);
        expect(
          find.textContaining('Requests are not available yet.'),
          findsNothing,
        );
        pendingOptions.complete(loadedOptions);
        await tester.pumpAndSettle();
        expect(find.byType(LoadingSkeleton), findsOneWidget);
        expect(
          find.textContaining('Requests are not available yet.'),
          findsNothing,
        );
        expect(find.text('Student status'), findsNothing);
        pendingChoices.completeError(const AppException('Network failed'));
        await tester.pumpAndSettle();
        expect(
          find.text("We couldn't load the form. Try again."),
          findsOneWidget,
        );
        expect(
          find.textContaining('Requests are not available yet.'),
          findsNothing,
        );
        retry = true;
        await tap(tester, find.text('Retry'));
        expect(optionLoads, 2);
        expect(
          find.text("We couldn't load the form. Try again."),
          findsNothing,
        );
        expect(
          find.textContaining('Requests are not available yet.'),
          emptyOptions ? findsOneWidget : findsNothing,
        );
        expect(find.text('Student status'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('Request requires documents, purpose and both consent choices', (
    tester,
  ) async {
    final repository = FakeStudentRepository();
    await open(tester, repository);
    await tap(tester, find.text('Request clearance'));
    await select(tester, 'Student status', 'Graduating');
    await fillIdentity(tester);
    await tap(tester, find.text('Submit request'));
    expect(repository.submissions, isEmpty);
    expect(find.text('Choose at least one document.'), findsOneWidget);
    expect(find.text('Choose a purpose.'), findsOneWidget);
    expect(find.text('Accept the terms to submit.'), findsOneWidget);
    await tap(tester, find.widgetWithText(CheckboxListTile, 'TOR'));
    await select(tester, 'Purpose', 'Employment');
    await tap(
      tester,
      find.widgetWithText(
        CheckboxListTile,
        'I accept the terms and conditions.',
      ),
    );
    await tap(
      tester,
      find.widgetWithText(
        CheckboxListTile,
        'I have read the notice and consent to processing my data for clearance.',
      ),
    );
    await tap(tester, find.text('Submit request'));
    expect(repository.submissions.single.toDetails()['document_type_ids'], [
      'doc',
    ]);
    expect(repository.submissions.single.toDetails()['purpose_id'], 'purpose');
    expect(repository.submissions.single.toDetails()['terms_version'], 'v1');
  });
  testWidgets(
    'Reference recovery verifies email then shows only inbox confirmation',
    (tester) async {
      await open(tester, FakeStudentRepository());
      await tap(tester, find.text('Check status'));
      await tap(tester, find.text('Find my reference number'));
      await tester.enterText(field('Email'), 'student@example.com');
      await verifyEmail(tester);
      await tap(tester, find.text('Email my references'));
      expect(
        find.textContaining('Check your inbox for your reference numbers.'),
        findsOneWidget,
      );
      expect(field('Email'), findsNothing);
      expect(find.byType(OtpField), findsNothing);
    },
  );

  testWidgets(
    'Rejected request resubmits with fixed identity and same reference, then refreshes status',
    (tester) async {
      final repository = FakeStudentRepository()
        ..requests = [
          requestFixture(status: 'rejected', rejectionStage: 'signatory'),
        ];
      // Resubmission works even when the original term no longer accepts new requests.
      repository.configuredOptions = StudentOptions(
        programs: options.programs,
        terms: [],
        reasons: options.reasons,
        activeTypes: options.activeTypes,
      );
      await open(tester, repository);
      await tap(tester, find.text('Check status'));
      await tester.enterText(field('Student ID'), '2026-001');

      await tap(tester, find.widgetWithText(FilledButton, 'Check Status'));
      await tap(tester, find.text('Correct and resubmit'));
      expect(find.text('Return your library book.'), findsOneWidget);
      expect(field('Student ID'), findsNothing);
      expect(find.byType(BirthdateField), findsNothing);
      expect(find.text('Program'), findsNothing);
      await tester.enterText(field('Full name'), 'Corrected Student');
      await tester.enterText(field('Email'), 'corrected@example.invalid');
      await verifyEmail(tester);
      await select(tester, 'Reason', 'Financial Difficulties');
      await select(tester, 'Destination course', 'BSED - Education');
      await tap(tester, find.text('Resubmit request'));
      expect(repository.resubmissions, isEmpty);
      await tap(tester, find.widgetWithText(CheckboxListTile, 'TOR'));
      await select(tester, 'Purpose', 'Employment');
      await tap(
        tester,
        find.widgetWithText(
          CheckboxListTile,
          'I accept the terms and conditions.',
        ),
      );
      await tap(
        tester,
        find.widgetWithText(
          CheckboxListTile,
          'I have read the notice and consent to processing my data for clearance.',
        ),
      );
      repository.failSubmit = true;
      await tap(tester, find.text('Resubmit request'));
      expect(find.text('Resubmission unavailable.'), findsOneWidget);
      expect(
        tester.widget<TextFormField>(field('Full name')).controller!.text,
        'Corrected Student',
      );
      repository.failSubmit = false;
      await tap(tester, find.text('Resubmit request'));
      expect(repository.resubmittedId, 'request');
      expect(repository.resubmissions.single.studentId, '');
      expect(repository.resubmissions.single.programId, 'program-a');
      expect(repository.resubmissions.single.kind, StudentKind.shiftee);
      expect(repository.submissions, isEmpty);
      expect(find.text('Request resubmitted'), findsOneWidget);
      expect(find.text('EVSU-7K3M9Q2X'), findsOneWidget);
      repository.requests = [requestFixture()];
      await tap(tester, find.widgetWithText(FilledButton, 'Check Status'));
      expect(repository.lookups.length, 2);
      expect(find.text('Correct and resubmit'), findsNothing);
      expect(find.text('Clearance in progress'), findsOneWidget);
    },
  );

  testWidgets('Resubmission asks before discarding corrections', (
    tester,
  ) async {
    final repository = FakeStudentRepository()
      ..requests = [
        requestFixture(status: 'rejected', rejectionStage: 'verification'),
      ];
    await open(tester, repository);
    await tap(tester, find.text('Check status'));
    await tester.enterText(field('Student ID'), '2026-001');

    await tap(tester, find.widgetWithText(FilledButton, 'Check Status'));
    await tap(tester, find.text('Correct and resubmit'));
    await tester.enterText(field('Full name'), 'Correction');
    await tap(tester, find.byTooltip('Back'));
    expect(find.text('Discard changes?'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(
      tester.widget<TextFormField>(field('Full name')).controller!.text,
      'Correction',
    );
    expect(repository.resubmissions, isEmpty);
  });

  testWidgets(
    'Submission errors retain the form and pending submits cannot be repeated',
    (tester) async {
      final repository = FakeStudentRepository()..failSubmit = true;
      await open(tester, repository);
      await tap(tester, find.text("Request clearance"));
      await select(tester, 'Student status', 'Graduated');
      await fillIdentity(tester);
      await tap(tester, find.widgetWithText(CheckboxListTile, 'TOR'));
      await select(tester, 'Purpose', 'Employment');
      await tap(
        tester,
        find.widgetWithText(
          CheckboxListTile,
          'I accept the terms and conditions.',
        ),
      );
      await tap(
        tester,
        find.widgetWithText(
          CheckboxListTile,
          'I have read the notice and consent to processing my data for clearance.',
        ),
      );
      await tap(tester, find.text('Submit request'));
      expect(
        find.textContaining('Submission could not be accepted.'),
        findsOneWidget,
      );
      expect(find.text('Request submitted'), findsNothing);
      repository.failSubmit = false;
      repository.pendingSubmit = Completer<String>();
      await tester.ensureVisible(find.text('Submit request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit request'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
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
      await tap(tester, find.text("Request clearance"));
      expect(tester.widget<AppBar>(find.byType(AppBar)).title, isNull);
      expect(find.text('Check status'), findsOneWidget);
      expect(
        find.textContaining('Academic standing information is processed.'),
        findsNothing,
      );
      await tap(tester, find.text('Read full notice'));
      expect(
        find.textContaining('Academic standing information is processed.'),
        findsOneWidget,
      );
      await tap(tester, find.widgetWithText(TextButton, 'Close'));
      await select(tester, 'Student status', 'Shiftee');
      await select(tester, 'Reason', 'Other');
      await tap(tester, find.byTooltip('Close'));
      expect(tester.takeException(), isNull);
      await tap(tester, find.text('Check status'));
      await tester.enterText(field('Student ID'), '2026-001');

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
          verificationToken: 'verified-token',
          email: 'student@example.invalid',
          programId: 'a',
          termId: 'term',
          kind: kind,
          consent: true,
          reasonId: 'stale-reason',
          destinationId: 'stale-destination',
          otherReason: 'stale-text',
        ).toDetails();
        expect(body['student_id'], 'AB123');
        expect(body.containsKey('birthdate'), false);
        expect(
          body['student_type_code'],
          kind == StudentKind.graduated ? 'alumni' : kind.type,
        );
        expect(body['reason_id'], isNull);
        expect(body['destination_program_id'], isNull);
        expect(body['other_reason'], isNull);
      }
    },
  );

  testWidgets(
    'No-login request validates identity, email and consent before submitting',
    (tester) async {
      final repository = FakeStudentRepository();
      await open(tester, repository);
      await tap(tester, find.text("Request clearance"));
      await select(tester, 'Student status', 'Graduating');
      await tap(tester, find.text('Submit request'));
      expect(repository.submissions, isEmpty);
      expect(find.byType(BirthdateField), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Submit request'),
            )
            .onPressed,
        isNull,
      );
      await fillIdentity(tester);
      await tap(tester, find.widgetWithText(CheckboxListTile, 'TOR'));
      await select(tester, 'Purpose', 'Employment');
      await tap(
        tester,
        find.widgetWithText(
          CheckboxListTile,
          'I accept the terms and conditions.',
        ),
      );
      await tap(
        tester,
        find.widgetWithText(
          CheckboxListTile,
          'I have read the notice and consent to processing my data for clearance.',
        ),
      );
      expect(find.text('Your consent is required to submit.'), findsNothing);
      await tap(tester, find.text('Submit request'));
      expect(repository.submissions.single.kind, StudentKind.graduating);
      expect(repository.submissions.single.consent, isTrue);
      expect(find.text('Request submitted'), findsOneWidget);
      expect(find.text('EVSU-7K3M9Q2X'), findsOneWidget);
      expect(find.text('Log in'), findsNothing);
    },
  );

  testWidgets(
    'Shiftee requires survey, Other explanation and different destination',
    (tester) async {
      final repository = FakeStudentRepository();
      await open(tester, repository);
      await tap(tester, find.text("Request clearance"));
      await select(tester, 'Student status', 'Shiftee');
      await fillIdentity(tester);
      await tap(tester, find.widgetWithText(CheckboxListTile, 'TOR'));
      await select(tester, 'Purpose', 'Employment');
      await tap(
        tester,
        find.widgetWithText(
          CheckboxListTile,
          'I accept the terms and conditions.',
        ),
      );
      await tap(
        tester,
        find.widgetWithText(
          CheckboxListTile,
          'I have read the notice and consent to processing my data for clearance.',
        ),
      );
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
      await tap(tester, find.text("Request clearance"));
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
      await tap(tester, find.widgetWithText(CheckboxListTile, 'TOR'));
      await select(tester, 'Purpose', 'Employment');
      await tap(
        tester,
        find.widgetWithText(
          CheckboxListTile,
          'I accept the terms and conditions.',
        ),
      );
      await tap(
        tester,
        find.widgetWithText(
          CheckboxListTile,
          'I have read the notice and consent to processing my data for clearance.',
        ),
      );
      await tap(tester, find.text('Submit request'));
      expect(repository.submissions.single.destinationId, isNull);
      expect(repository.submissions.single.otherReason, isNull);
      expect(repository.submissions.single.reasonId, 'financial');
    },
  );

  testWidgets('FHE exemption submits no request', (tester) async {
    final repository = FakeStudentRepository();
    await open(tester, repository);
    await tap(tester, find.text("Request clearance"));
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
    await tap(tester, find.text("Request clearance"));
    expect(find.text("We couldn't load the form. Try again."), findsOneWidget);
    repository.failOptions = false;
    repository.configuredOptions = const StudentOptions(
      programs: [],
      terms: [],
      reasons: [],
      activeTypes: {'graduating'},
    );
    await tap(tester, find.text('Retry'));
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
    'Check Status requires a reference and clears results when credentials change',
    (tester) async {
      final repository = FakeStudentRepository();
      await open(tester, repository);
      await tap(tester, find.widgetWithText(OutlinedButton, 'Check status'));
      await tap(tester, find.widgetWithText(FilledButton, 'Check Status'));
      expect(repository.lookups, isEmpty);
      await tester.enterText(field('Student ID'), '2026-001');

      await tap(tester, find.widgetWithText(FilledButton, 'Check Status'));
      expect(repository.lookups.single, '2026-001');
      expect(find.text('EVSU-7K3M9Q2X'), findsOneWidget);
      expect(find.text('Custom School Office'), findsOneWidget);
      final topFirst = tester.getTopLeft(find.text('Accountant Designate')).dy;
      expect(
        topFirst,
        lessThan(tester.getTopLeft(find.text('Custom School Office')).dy),
      );
      await tester.enterText(field('Student ID'), 'different-id');
      await tester.pumpAndSettle();
      expect(find.text('EVSU-7K3M9Q2X'), findsNothing);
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
    await tap(tester, find.widgetWithText(OutlinedButton, 'Check status'));
    await tester.enterText(field('Student ID'), '2026-001');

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
          requestFixture(
            status: 'rejected',
            rejectionStage: 'signatory',
            reference: 'EVSU-ABCD-EFGH-JKLM',
          ),
        ];
      await open(tester, repository);
      await tap(tester, find.widgetWithText(OutlinedButton, 'Check status'));
      await tester.enterText(field('Student ID'), '2026-001');

      await tap(tester, find.widgetWithText(FilledButton, 'Check Status'));
      expect(find.byType(RequestTimeline), findsNWidgets(2));
      expect(find.text('Completion date: Oct 28, 2026'), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      expect(
        tester.widget<QrImageView>(find.byType(QrImageView)).semanticsLabel,
        'Clearance QR reference EVSU-7K3M9Q2X',
      );
      expect(find.text('EVSU-7K3M9Q2X'), findsOneWidget);
      expect(find.text('EVSU-ABCD-EFGH-JKLM'), findsOneWidget);
      expect(find.text('Return your library book.'), findsOneWidget);
      expect(find.byType(Chip), findsNothing);
      expect(find.text('Approved'), findsWidgets);
      expect(find.text('Not yet reached'), findsWidgets);
      expect(find.text('History'), findsNWidgets(2));
      expect(find.text('Custom School Office rejected'), findsNothing);
      for (final result in find.byType(RequestTimeline).evaluate()) {
        final card = find.descendant(
          of: find.byWidget(result.widget),
          matching: find.byType(AppCard),
        );
        expect(card, findsOneWidget);
      }
      await tap(tester, find.text('History').last);
      expect(find.text('Custom School Office rejected'), findsOneWidget);
      expect(find.text('Oct 22, 2026'), findsOneWidget);
    },
  );

  testWidgets('Status collects only the reference number', (tester) async {
    await open(tester, FakeStudentRepository());
    await tap(tester, find.widgetWithText(OutlinedButton, 'Check status'));
    expect(field('Reference number'), findsOneWidget);
    expect(find.byType(BirthdateField), findsNothing);
  });

  testWidgets(
    'Status skeleton blocks duplicate lookups and pull-to-refresh uses the same credentials',
    (tester) async {
      final repository = FakeStudentRepository()
        ..pendingLookup = Completer<List<StudentRequest>>();
      await open(tester, repository);
      await tap(tester, find.widgetWithText(OutlinedButton, 'Check status'));
      // Pulling on an empty form must not submit or show validation errors.
      final refresh = tester.widget<RefreshIndicator>(
        find.byType(RefreshIndicator),
      );
      await refresh.onRefresh();
      expect(repository.lookups, isEmpty);
      await tester.enterText(field('Student ID'), '2026-001');

      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Check Status'),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Check Status'));
      await tester.pump();
      expect(find.byType(LoadingSkeleton), findsOneWidget);
      expect(find.byType(RequestTimeline), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Checking...'),
            )
            .onPressed,
        isNull,
      );
      await refresh.onRefresh();
      expect(repository.lookups, hasLength(1));
      repository.pendingLookup!.complete([requestFixture()]);
      await tester.pumpAndSettle();
      expect(find.byType(LoadingSkeleton), findsNothing);
      repository.pendingLookup = null;
      repository.requests = [requestFixture(status: 'completed')];
      await tester.drag(
        find.byType(SingleChildScrollView).last,
        const Offset(0, 600),
      );
      await tester.pumpAndSettle();
      expect(repository.lookups, ['2026-001', '2026-001']);
      expect(find.text('Completion date: Oct 28, 2026'), findsOneWidget);
    },
  );

  testWidgets(
    'Offline banner responds to connection changes without automatic lookups',
    (tester) async {
      final connection = StreamController<bool>();
      addTearDown(connection.close);
      final repository = FakeStudentRepository();
      await open(tester, repository, connection: connection.stream);
      await tap(tester, find.widgetWithText(OutlinedButton, 'Check status'));
      connection.add(true);
      await tester.pumpAndSettle();
      expect(find.textContaining("You're offline"), findsOneWidget);
      connection.add(false);
      await tester.pumpAndSettle();
      expect(find.textContaining("You're offline"), findsNothing);
      expect(repository.lookups, isEmpty);
    },
  );

  testWidgets(
    'Copy keeps the complete reference, gives feedback, and history stays collapsed initially',
    (tester) async {
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          calls.add(call);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final request = requestFixture();
      request.data['history'] = [
        {
          'action': 'verified',
          'step_order': null,
          'remarks': null,
          'occurred_at': '2026-10-21T08:00:00Z',
          'staff_name': 'Private Staff Name',
        },
      ];
      final repository = FakeStudentRepository()..requests = [request];
      await open(tester, repository);
      await tap(tester, find.widgetWithText(OutlinedButton, 'Check status'));
      await tester.enterText(field('Student ID'), '2026-001');

      await tap(tester, find.widgetWithText(FilledButton, 'Check Status'));
      expect(
        calls.any(
          (call) =>
              call.method == 'HapticFeedback.vibrate' &&
              call.arguments == 'HapticFeedbackType.lightImpact',
        ),
        isTrue,
      );
      expect(find.text('Oct 20, 2026'), findsOneWidget);
      expect(find.textContaining('Approved \u00b7 Oct 20'), findsNothing);
      expect(find.text('Registrar verified'), findsNothing);
      await tap(tester, find.byTooltip('Copy reference code'));
      expect(
        calls
            .firstWhere((call) => call.method == 'Clipboard.setData')
            .arguments,
        {'text': 'EVSU-7K3M9Q2X'},
      );
      expect(find.text('Copied'), findsOneWidget);
      await tap(tester, find.text('History'));
      expect(find.text('Registrar verified'), findsOneWidget);
      expect(find.text('Private Staff Name'), findsNothing);
      await tap(tester, find.text('History'));
      expect(find.text('Registrar verified'), findsNothing);
    },
  );

  for (final reference in [
    'EVSU-7K3M9Q2X',
    'EVSU-0123456789ABCDEF0123456789ABCDEF',
    '0123456789abcdef0123456789abcdef',
  ]) {
    testWidgets('Status displays and copies stored reference $reference', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = call.arguments['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final repository = FakeStudentRepository()
        ..requests = [
          requestFixture(status: 'completed', reference: reference),
        ];
      await open(tester, repository);
      await tap(tester, find.widgetWithText(OutlinedButton, 'Check status'));
      await tester.enterText(field('Student ID'), '2026-001');

      await tap(tester, find.widgetWithText(FilledButton, 'Check Status'));
      expect(find.text(reference), findsOneWidget);
      await tap(tester, find.byTooltip('Copy reference code'));
      expect(copied, reference);
      expect(find.text('Copied'), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
