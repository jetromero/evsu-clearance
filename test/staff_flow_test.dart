import 'dart:async';

import 'package:evsu_clearance/app.dart';
import 'package:evsu_clearance/auth/application/auth_controller.dart';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:evsu_clearance/core/utils/app_error.dart';
import 'package:evsu_clearance/staff/data/staff_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_repositories.dart';

class FakeStaffRepository implements StaffRepository {
  final request = StaffRequest({
    'id': 'request-1',
    'reference_code': 'EVSU-ABC23456',
    'student_name': 'Test Student',
    'student_id': '2026-001',
    'submitted_at': '2026-10-28T02:00:00Z',
    'current_step_order': 2,
    'student_type_code': 'alumni',
    'undergraduate_category': null,
    'programs': {'name': 'Test Program'},
    'academic_terms': {'name': 'Test Term'},
    'clearance_approvals': [
      {
        'step_order': 1,
        'position_name': 'First office',
        'status': 'approved',
        'acted_at': '2026-10-29',
      },
      {
        'step_order': 2,
        'position_name': 'Accountant Designate',
        'status': 'pending',
      },
      {
        'step_order': 3,
        'position_name': 'Last office',
        'status': 'not_reached',
      },
    ],
  });
  bool pending = true, fail = false, failLoad = false;
  bool loseResponse = false;
  String outcome = 'in_progress';
  int decisions = 0, loads = 0, lists = 0;
  int? step;
  bool? approved;
  String? remarks;
  Completer<void>? decision;

  @override
  Future<List<StaffRequest>> listPending(int page) async {
    lists++;
    if (failLoad) throw const AppException('Could not load requests.');
    return pending && page == 0 ? [request] : [];
  }

  @override
  Future<StaffRequest?> loadPending(String id) async {
    loads++;
    return pending ? request : null;
  }

  @override
  Future<String> decide(
    String id,
    int step, {
    required bool approve,
    required String remarks,
  }) async {
    decisions++;
    this.step = step;
    approved = approve;
    this.remarks = remarks.trim();
    if (decision != null) await decision!.future;
    if (loseResponse) pending = false;
    if (fail || loseResponse) {
      throw const AppException('Connection lost. Refresh before retrying.');
    }
    pending = false;
    return approve ? outcome : 'rejected';
  }
}

Future<void> openStaff(WidgetTester tester, FakeStaffRepository repo) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final auth = FakeAuthRepository(profile: testProfile(), signedIn: true);
  addTearDown(auth.events.close);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        staffRepositoryProvider.overrideWithValue(repo),
      ],
      child: const ClearanceApp(),
    ),
  );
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
}

void main() {
  test('Only ready staff can open a request detail route', () {
    for (final role in StaffRole.values) {
      final state = AccessState(
        AccessStatus.ready,
        profile: testProfile(role: role),
      );
      expect(
        accessRedirect(state, '/staff/request/request-1'),
        role == StaffRole.staff ? null : role.homePath,
      );
    }
    expect(
      accessRedirect(
        const AccessState(AccessStatus.signedOut),
        '/staff/request/request-1',
      ),
      '/auth/login',
    );
    expect(
      accessRedirect(
        AccessState(AccessStatus.ready, profile: testProfile(mustChange: true)),
        '/staff/request/request-1',
      ),
      '/auth/change-password',
    );
  });

  for (final finalStep in [false, true]) {
    testWidgets(
      'Approval saves remarks, removes request, and reports ${finalStep ? 'final Registrar review' : 'next signatory'}',
      (tester) async {
        final repo = FakeStaffRepository()
          ..outcome = finalStep ? 'awaiting_final_confirmation' : 'in_progress';
        await openStaff(tester, repo);
        await press(tester, 'Test Student');
        expect(find.text('First office'), findsOneWidget);
        expect(find.text('Approved'), findsOneWidget);
        expect(find.text('Not yet reached'), findsOneWidget);
        await tester.enterText(
          find.byType(TextFormField),
          'Documents checked.',
        );
        await press(tester, 'Approve');
        expect(repo.decisions, 1);
        expect(repo.approved, isTrue);
        expect(repo.step, 2);
        expect(repo.remarks, 'Documents checked.');
        expect(find.text('No pending requests'), findsOneWidget);
        expect(
          find.text(
            finalStep
                ? 'Approved. Awaiting Registrar final confirmation.'
                : 'Approved. Sent to the next signatory.',
          ),
          findsOneWidget,
        );
        expect(find.text('Discard changes?'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Approve accepts blank remarks and blocks duplicate taps while saving',
    (tester) async {
      final repo = FakeStaffRepository()..decision = Completer<void>();
      await openStaff(tester, repo);
      await press(tester, 'Test Student');
      await tester.ensureVisible(find.text('Approve'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Approve'));
      await tester.pump();
      expect(find.text('Approving...'), findsOneWidget);
      await tester.tap(find.text('Approving...'));
      await tester.pump();
      expect(repo.decisions, 1);
      expect(repo.remarks, '');
      repo.decision!.complete();
      await tester.pumpAndSettle();
      expect(find.text('No pending requests'), findsOneWidget);
    },
  );

  testWidgets(
    'Reject requires remarks and confirmation; cancel preserves them',
    (tester) async {
      final repo = FakeStaffRepository();
      await openStaff(tester, repo);
      await press(tester, 'Test Student');
      await press(tester, 'Reject');
      expect(repo.decisions, 0);
      expect(
        find.text('Enter a reason so the student knows what to correct.'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byType(TextFormField),
        'Return the borrowed books.',
      );
      await press(tester, 'Reject');
      await press(tester, 'Cancel');
      expect(repo.decisions, 0);
      expect(find.text('Return the borrowed books.'), findsOneWidget);
      await press(tester, 'Reject');
      await press(tester, 'Reject');
      expect(repo.decisions, 1);
      expect(repo.approved, isFalse);
      expect(repo.remarks, 'Return the borrowed books.');
      expect(find.text('No pending requests'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Failed decision retains remarks and allows retry after rechecking access',
    (tester) async {
      final repo = FakeStaffRepository()..fail = true;
      await openStaff(tester, repo);
      await press(tester, 'Test Student');
      await tester.enterText(find.byType(TextFormField), 'Keep these remarks.');
      await press(tester, 'Approve');
      expect(
        find.text('Connection lost. Refresh before retrying.'),
        findsOneWidget,
      );
      expect(find.text('Keep these remarks.'), findsOneWidget);
      expect(repo.loads, greaterThan(1));
      repo.fail = false;
      await press(tester, 'Approve');
      expect(repo.decisions, 2);
      expect(find.text('No pending requests'), findsOneWidget);
    },
  );

  testWidgets(
    'Lost response reloads eligibility and prevents repeating a saved decision',
    (tester) async {
      final repo = FakeStaffRepository()..loseResponse = true;
      await openStaff(tester, repo);
      await press(tester, 'Test Student');
      await press(tester, 'Approve');
      expect(find.text('Request no longer pending'), findsOneWidget);
      expect(find.text('Approve'), findsNothing);
      expect(repo.decisions, 1);
    },
  );

  testWidgets(
    'Android back confirms discarding remarks and Cancel preserves input',
    (tester) async {
      final repo = FakeStaffRepository();
      await openStaff(tester, repo);
      await press(tester, 'Test Student');
      await tester.enterText(find.byType(TextFormField), 'Unsaved review');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await press(tester, 'Cancel');
      expect(find.text('Unsaved review'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await press(tester, 'Discard');
      expect(find.text('Pending requests'), findsOneWidget);
      expect(repo.decisions, 0);
    },
  );

  testWidgets(
    'Queue load errors can be retried and empty queues support pull to refresh',
    (tester) async {
      final repo = FakeStaffRepository()..failLoad = true;
      await openStaff(tester, repo);
      expect(find.text('Could not load requests.'), findsOneWidget);
      repo.failLoad = false;
      repo.pending = false;
      await press(tester, 'Retry');
      expect(find.text('No pending requests'), findsOneWidget);
      final before = repo.lists;
      await tester.drag(find.byType(ListView), const Offset(0, 350));
      await tester.pumpAndSettle();
      expect(repo.lists, greaterThan(before));
    },
  );
}
