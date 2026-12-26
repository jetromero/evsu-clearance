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
import 'package:qr_flutter/qr_flutter.dart';

import 'support/fake_repositories.dart';

class FakeFinalRepository implements RegistrarFinalRepository {
  final request = FinalConfirmationRequest({
    'id': 'final-1',
    'status': 'awaiting_final_confirmation',
    'registrar_verified_at': '2026-10-28T03:00:00Z',
    'reference_code': 'EVSU-ABC23456',
    'student_name': 'Test Student',
    'student_id': '2026-001',
    'programs': {'name': 'Test Program'},
    'academic_terms': {'name': 'Test Term'},
    'student_type_code': 'alumni',
    'undergraduate_category': null,
    'submitted_at': '2026-10-28T02:00:00Z',
    'ready_at': '2026-10-29T02:00:00Z',
    'approval_count': 3,
  });
  bool ready = true,
      failLoad = false,
      failConfirm = false,
      loseResponse = false;
  int confirmations = 0, loads = 0;
  final completedAt = '2026-10-30T02:00:00Z';
  Completer<void>? decision;

  @override
  Future<List<FinalConfirmationRequest>> listReady(int page) async {
    loads++;
    if (failLoad) {
      throw const AppException('Final requests could not be loaded.');
    }
    return ready && page == 0 ? [request] : [];
  }

  @override
  Future<String> confirm(String id) async {
    confirmations++;
    if (decision != null) await decision!.future;
    if (loseResponse) ready = false;
    if (failConfirm || loseResponse) {
      throw const AppException('Connection lost. Refresh before retrying.');
    }
    ready = false;
    return completedAt;
  }
}

class FakeFinalRejectionRepository implements RegistrarRepository {
  FakeFinalRejectionRepository(this.finalReview);
  final FakeFinalRepository finalReview;
  String? reason, expectedStatus;
  @override
  Future<List<RegistrarRequest>> listSubmitted(int page) async => [];
  @override
  Future<RegistrarRequest?> loadSubmitted(
    String id, {
    String status = 'submitted',
    int? step,
  }) async => status == 'awaiting_final_confirmation' && finalReview.ready
      ? finalReview.request
      : null;
  @override
  Future<void> verify(String id) async =>
      throw StateError('Not awaiting verification');
  @override
  Future<void> reject(
    String id,
    String reason, {
    String status = 'submitted',
    int? step,
  }) async {
    expectedStatus = status;
    this.reason = reason;
    finalReview.ready = false;
  }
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

Future<void> openFinal(
  WidgetTester tester,
  FakeFinalRepository repository, {
  RegistrarRepository? rejections,
}) async {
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
      retry: (_, _) => null,
      overrides: [
        approvalRepositoryProvider.overrideWith(
          (ref) => WorkflowApprovals(ref),
        ),
        requestDetailProvider.overrideWith(
          (ref, id) async =>
              (await ref
                      .watch(registrarRepositoryProvider)
                      .loadSubmitted(id, status: 'awaiting_final_confirmation'))
                  ?.data,
        ),
        authRepositoryProvider.overrideWithValue(auth),
        analyticsRepositoryProvider.overrideWithValue(RequestTerms()),
        registrarQueueProvider(0).overrideWith((ref) async => []),
        registrarFinalRepositoryProvider.overrideWithValue(repository),

        registrarRepositoryProvider.overrideWithValue(
          rejections ?? FakeFinalRejectionRepository(repository),
        ),
      ],
      child: const ClearanceApp(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Confirm'),
    ),
  );
  await tester.pumpAndSettle();
  if (find.byType(RequestRow).evaluate().isNotEmpty) {
    await tester.tap(find.byType(RequestRow));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets(
    'Final rejection requires remarks and confirmation and returns to the queue',
    (tester) async {
      final finalReview = FakeFinalRepository();
      final rejections = FakeFinalRejectionRepository(finalReview);
      await openFinal(tester, finalReview, rejections: rejections);
      await press(tester, 'Reject');
      expect(find.text('Reason for rejection'), findsOneWidget);
      await press(tester, 'Reject request');
      expect(
        find.text('Enter a reason so the student knows what to correct.'),
        findsOneWidget,
      );
      expect(rejections.reason, isNull);
      await tester.enterText(
        find.byType(TextFormField),
        'Correct the final document.',
      );
      await press(tester, 'Reject request');
      await press(tester, 'Cancel');
      expect(rejections.reason, isNull);
      await press(tester, 'Reject request');
      await press(tester, 'Reject');
      expect(rejections.expectedStatus, 'awaiting_final_confirmation');
      expect(rejections.reason, 'Correct the final document.');
      expect(find.text('No matching requests'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  test('Final confirmation is restricted to a ready Registrar', () {
    for (final role in StaffRole.values) {
      expect(
        accessRedirect(
          AccessState(AccessStatus.ready, profile: testProfile(role: role)),
          '/registrar/final',
        ),
        role == StaffRole.registrar ? null : role.homePath,
      );
    }
    expect(
      accessRedirect(
        const AccessState(AccessStatus.signedOut),
        '/registrar/final',
      ),
      '/auth/login',
    );
    expect(
      accessRedirect(
        AccessState(
          AccessStatus.ready,
          profile: testProfile(role: StaffRole.registrar, mustChange: true),
        ),
        '/registrar/final',
      ),
      '/auth/change-password',
    );
    expect(
      accessRedirect(
        AccessState(
          AccessStatus.ready,
          profile: testProfile(role: StaffRole.registrar),
          isRecovery: true,
        ),
        '/registrar/final',
      ),
      '/auth/reset-password',
    );
  });

  testWidgets(
    'Confirmation requires consent and student sees Completed, date and QR',
    (tester) async {
      final repo = FakeFinalRepository();
      await openFinal(tester, repo);
      expect(find.text('Request details'), findsOneWidget);
      expect(find.text('Details'), findsOneWidget);
      expect(find.text('Progress'), findsOneWidget);
      await press(tester, 'Confirm');
      expect(repo.confirmations, 0);
      expect(find.text('Complete clearance?'), findsOneWidget);
      await press(tester, 'Cancel');
      expect(repo.confirmations, 0);
      await press(tester, 'Confirm');
      await press(tester, 'Confirm');
      expect(repo.confirmations, 1);
      expect(find.text('No matching requests'), findsOneWidget);
      expect(find.textContaining('Oct 30, 2026'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: RequestTimeline(
                request: StudentRequest({
                  'request_id': 'final-1',
                  'reference_code': repo.request.reference,
                  'status': 'completed',
                  'program': 'Test Program',
                  'academic_term': 'Test Term',
                  'submitted_at': '2026-10-28',
                  'registrar_verified_at': '2026-10-28',
                  'completed_at': repo.completedAt,
                  'qr_eligible': true,
                  'qr_content': repo.request.reference,
                  'steps': [
                    {
                      'step_order': 1,
                      'position': 'Accountant Designate',
                      'status': 'approved',
                      'acted_at': '2026-10-29',
                    },
                  ],
                  'history': [
                    {
                      'action': 'confirmed',
                      'step_order': null,
                      'occurred_at': repo.completedAt,
                    },
                  ],
                }),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Completed'), findsNWidgets(2));
      expect(find.text('Completion date: Oct 30, 2026'), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.text(repo.request.reference), findsOneWidget);
      await press(tester, 'History');
      expect(find.text('Registrar final confirmation'), findsNWidgets(2));
    },
  );

  testWidgets('Confirm shows progress and blocks duplicate saves', (
    tester,
  ) async {
    final repo = FakeFinalRepository()..decision = Completer<void>();
    await openFinal(tester, repo);
    await press(tester, 'Confirm');
    final confirm = find.descendant(
      of: find.byType(Dialog),
      matching: find.widgetWithText(FilledButton, 'Confirm'),
    );
    await tester.tap(confirm);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Confirming...'), findsOneWidget);
    await tester.tap(find.text('Confirming...'));
    await tester.pump();
    expect(repo.confirmations, 1);
    repo.decision!.complete();
    await tester.pumpAndSettle();
    expect(find.text('No matching requests'), findsOneWidget);
  });

  testWidgets(
    'Failed confirmation refreshes eligibility and permits confirmed retry',
    (tester) async {
      final repo = FakeFinalRepository()..failConfirm = true;
      await openFinal(tester, repo);
      final loadsBefore = repo.loads;
      await press(tester, 'Confirm');
      await press(tester, 'Confirm');
      expect(
        find.text('Connection lost. Refresh before retrying.'),
        findsOneWidget,
      );
      expect(repo.loads, greaterThan(loadsBefore));
      repo.failConfirm = false;
      await press(tester, 'Confirm');
      await press(tester, 'Confirm');
      expect(repo.confirmations, 2);
      expect(find.text('No matching requests'), findsOneWidget);
    },
  );

  testWidgets('A saved completion with a lost response cannot be repeated', (
    tester,
  ) async {
    final repo = FakeFinalRepository()..loseResponse = true;
    await openFinal(tester, repo);
    await press(tester, 'Confirm');
    await press(tester, 'Confirm');
    expect(find.text('No matching requests'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Confirm'), findsNothing);
    expect(repo.confirmations, 1);
  });

  testWidgets(
    'Loading failure offers retry; empty queue refreshes and Verify tab returns to verification',
    (tester) async {
      final repo = FakeFinalRepository()..failLoad = true;
      await openFinal(tester, repo);
      expect(find.text('Final requests could not be loaded.'), findsOneWidget);
      repo.failLoad = false;
      repo.ready = false;
      await press(tester, 'Retry');
      expect(find.text('No matching requests'), findsOneWidget);
      final loadsBefore = repo.loads;
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 350));
      await tester.pumpAndSettle();
      expect(repo.loads, greaterThan(loadsBefore));
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Verify'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Verify'), findsOneWidget);
    },
  );
}
