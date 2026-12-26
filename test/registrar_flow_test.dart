import 'package:evsu_clearance/core/data/approval_repository.dart';
import 'support/workflow_approvals.dart';
import 'package:evsu_clearance/requests/data/request_detail_repository.dart';
import 'package:evsu_clearance/analytics/data/analytics_repository.dart';
import 'package:evsu_clearance/requests/presentation/request_row.dart';
import 'support/request_terms.dart';
import 'dart:async';

import 'package:evsu_clearance/app.dart';
import 'package:evsu_clearance/auth/application/auth_controller.dart';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:evsu_clearance/core/theme/app_theme.dart';
import 'package:evsu_clearance/core/utils/app_error.dart';
import 'package:evsu_clearance/registrar/data/registrar_repository.dart';
import 'package:evsu_clearance/student/domain/student_clearance.dart';
import 'package:evsu_clearance/student/presentation/request_timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_repositories.dart';

class FakeRegistrarRepository implements RegistrarRepository {
  final request = RegistrarRequest({
    'id': 'request-1',
    'status': 'submitted',
    'reference_code': 'EVSU-ABC23456',
    'student_name': 'Test Student',
    'student_id': '2026-001',
    'birthdate': '2000-01-02',
    'email': 'student@example.invalid',
    'submitted_at': '2026-10-28T02:00:00Z',
    'student_type_code': 'alumni',
    'undergraduate_category': null,
    'programs': {'name': 'Test Program'},
    'academic_terms': {'name': 'Test Term'},
  });
  bool pending = true, fail = false;
  String? rejection;
  int verifications = 0, rejections = 0;
  Completer<void>? decision;

  @override
  Future<List<RegistrarRequest>> listSubmitted(int page) async =>
      pending && page == 0 ? [request] : [];
  @override
  Future<RegistrarRequest?> loadSubmitted(
    String id, {
    String status = 'submitted',
    int? step,
  }) async => pending ? request : null;
  @override
  Future<void> verify(String id) async {
    verifications++;
    if (decision != null) await decision!.future;
    if (fail) throw const AppException('Check your connection and retry.');
    pending = false;
  }

  @override
  Future<void> reject(
    String id,
    String reason, {
    String status = 'submitted',
    int? step,
  }) async {
    rejections++;
    if (fail) throw const AppException('Check your connection and retry.');
    rejection = reason.trim();
    pending = false;
  }
}

Future<void> openRegistrar(
  WidgetTester tester,
  FakeRegistrarRepository repo,
) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final auth = FakeAuthRepository(
    profile: testProfile(role: StaffRole.registrar),
    signedIn: true,
  );
  addTearDown(auth.events.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        approvalRepositoryProvider.overrideWith(
          (ref) => WorkflowApprovals(ref),
        ),
        requestDetailProvider.overrideWith(
          (ref, id) async =>
              (await ref.watch(registrarRepositoryProvider).loadSubmitted(id))
                  ?.data,
        ),
        authRepositoryProvider.overrideWithValue(auth),
        analyticsRepositoryProvider.overrideWithValue(RequestTerms()),
        registrarRepositoryProvider.overrideWithValue(repo),
      ],
      child: const ClearanceApp(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byType(RequestRow));
  await tester.pumpAndSettle();
}

Future<void> press(WidgetTester tester, String label) async {
  final buttons = find.ancestor(
    of: find.text(label),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is FilledButton ||
          widget is OutlinedButton ||
          widget is TextButton,
    ),
  );
  final finder = buttons.evaluate().isNotEmpty
      ? buttons.last
      : find.text(label).last;
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
  if (label == 'Reject' &&
      find.widgetWithText(FilledButton, 'Continue').evaluate().isNotEmpty) {
    await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
    await tester.pumpAndSettle();
  }
}

void main() {
  test('Rejection route is restricted to a ready Registrar', () {
    for (final role in StaffRole.values) {
      final state = AccessState(
        AccessStatus.ready,
        profile: testProfile(role: role),
      );
      expect(
        accessRedirect(state, '/registrar/reject/request-1'),
        role == StaffRole.registrar ? null : role.homePath,
      );
    }
    expect(
      accessRedirect(
        const AccessState(AccessStatus.signedOut),
        '/registrar/reject/request-1',
      ),
      '/auth/login',
    );
  });

  testWidgets('Verify prevents double taps and removes the reviewed request', (
    tester,
  ) async {
    final repo = FakeRegistrarRepository()..decision = Completer<void>();
    await openRegistrar(tester, repo);
    expect(find.text('Jan 2, 2000'), findsNothing);
    final verify = find.widgetWithText(FilledButton, 'Verify');
    await tester.ensureVisible(verify);
    await tester.pumpAndSettle();
    await tester.tap(verify);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(Dialog), matching: find.text('Verify')),
    );
    await tester.pump();
    expect(find.text('Verifying...'), findsOneWidget);
    await tester.tap(find.text('Verifying...'));
    await tester.pump();
    expect(repo.verifications, 1);
    repo.decision!.complete();
    await tester.pumpAndSettle();
    expect(find.text('No matching requests'), findsOneWidget);
    expect(
      find.text('Request verified. Sent to the first signatory.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Reject requires a reason and confirmation; student sees saved reason',
    (tester) async {
      final repo = FakeRegistrarRepository();
      await openRegistrar(tester, repo);
      await press(tester, 'Reject');
      await press(tester, 'Reject request');
      expect(repo.rejections, 0);
      expect(
        find.text('Enter a reason so the student knows what to correct.'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byType(TextFormField),
        'Please correct your email address.',
      );
      await press(tester, 'Reject request');
      await press(tester, 'Cancel');
      expect(repo.rejections, 0);
      await press(tester, 'Reject request');
      await press(tester, 'Reject');
      expect(repo.rejections, 1);
      expect(find.text('No matching requests'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: RequestTimeline(
                request: StudentRequest({
                  'request_id': 'request-1',
                  'reference_code': 'EVSU-ABC23456',
                  'status': 'rejected',
                  'program': 'Test Program',
                  'academic_term': 'Test Term',
                  'submitted_at': '2026-10-28',
                  'rejection_stage': 'verification',
                  'rejection_remarks': repo.rejection,
                  'steps': [
                    {
                      'step_order': 1,
                      'position': 'Accountant Designate',
                      'status': 'not_reached',
                    },
                  ],
                  'history': [
                    {
                      'action': 'rejected',
                      'step_order': null,
                      'remarks': repo.rejection,
                      'occurred_at': '2026-10-30',
                    },
                  ],
                }),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(repo.rejection!), findsOneWidget);
      await press(tester, 'History');
      expect(find.text('Registrar rejected'), findsOneWidget);
    },
  );

  testWidgets('Rejection form asks before discarding input', (tester) async {
    final repo = FakeRegistrarRepository();
    await openRegistrar(tester, repo);
    await press(tester, 'Reject');
    await tester.enterText(find.byType(TextFormField), 'Unsaved reason');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await press(tester, 'Cancel');
    expect(find.text('Unsaved reason'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await press(tester, 'Discard');
    expect(find.text('Request details'), findsOneWidget);
    expect(repo.rejections, 0);
  });

  testWidgets('Failed verification retains the request and offers retry', (
    tester,
  ) async {
    final repo = FakeRegistrarRepository()..fail = true;
    await openRegistrar(tester, repo);
    await press(tester, 'Verify');
    await press(tester, 'Verify');
    expect(find.text('Check your connection and retry.'), findsOneWidget);
    expect(repo.pending, isTrue);
    repo.fail = false;
    await press(tester, 'Verify');
    await press(tester, 'Verify');
    expect(find.text('No matching requests'), findsOneWidget);
  });
}
