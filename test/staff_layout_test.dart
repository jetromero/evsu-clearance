import 'package:evsu_clearance/admin/data/admin_repository.dart';
import 'package:evsu_clearance/app.dart';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:evsu_clearance/core/widgets/compact_list_row.dart';
import 'package:evsu_clearance/core/widgets/summary_strip.dart';
import 'package:evsu_clearance/staff/data/staff_history_repository.dart';
import 'package:evsu_clearance/staff/data/staff_repository.dart';
import 'package:evsu_clearance/staff/presentation/pending_queue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_repositories.dart';
import 'support/fake_staff_repository.dart';

class _Directory extends FakeAdminRepository {
  @override
  Future<List<StaffProfile>> listStaff(int page) async =>
      staff.skip(page * staffPageSize).take(staffPageSize).toList();
}

class _History implements StaffHistoryRepository {
  final queries = <HistoryQuery>[];
  @override
  Future<StaffHistoryPage> load(HistoryQuery query) async {
    queries.add(query);
    return StaffHistoryPage(
      entries: [
        if (query.action != 'rejected' && query.search != 'missing')
          const StaffHistoryEntry({
            'id': 'audit-1',
            'student_name': 'Past Student',
            'program': 'Test Program',
            'reference_code': 'EVSU-HISTORY',
            'action': 'approved',
            'occurred_at': '2026-11-08T16:01:00Z',
            'remarks': 'Documents checked.',
            'position_name': 'Accountant Designate',
            'term': 'Test Term',
          }),
      ],
      totalCount: query.action == 'rejected' || query.search == 'missing'
          ? 0
          : 1,
      doneToday: 3,
    );
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _tab(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

void main() {
  for (final role in [StaffRole.admin, StaffRole.staff]) {
    testWidgets(
      '${role.label} compact rows fit a small phone with large text',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final auth = FakeAuthRepository(
          profile: testProfile(role: role),
          signedIn: true,
        );
        final request = FakeStaffRepository().request;
        request.data['clearance_approvals'][1]['became_actionable_at'] =
            DateTime.now()
                .toUtc()
                .subtract(const Duration(days: 6))
                .toIso8601String();
        final directory = _Directory()
          ..staff = [testProfile(name: 'Alexandria Example Signatory')];
        addTearDown(auth.events.close);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(auth),
              adminRepositoryProvider.overrideWithValue(directory),
              pendingRequestsProvider(0).overrideWith((ref) async => [request]),
              staffHistoryRepositoryProvider.overrideWithValue(_History()),
            ],
            child: const ClearanceApp(),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byType(CompactListRow));
        await tester.pumpAndSettle();
        expect(
          tester.getSize(find.byType(CompactListRow)).height,
          greaterThanOrEqualTo(64),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Staff search and filters find later pages; actions are in sheets',
    (tester) async {
      final directory = _Directory()
        ..staff = [
          for (var i = 0; i < 25; i++)
            testProfile(id: 'staff-$i', name: 'Signatory $i'),
          testProfile(
            id: 'registrar',
            name: 'Later Registrar',
            role: StaffRole.registrar,
          ),
          testProfile(
            id: 'inactive',
            name: 'Inactive Signatory',
            active: false,
          ),
        ];
      final auth = FakeAuthRepository(
        profile: testProfile(role: StaffRole.admin),
        signedIn: true,
      );
      addTearDown(auth.events.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(auth),
            adminRepositoryProvider.overrideWithValue(directory),
          ],
          child: const ClearanceApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Deactivate'), findsNothing);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      final registrarFilter = find.widgetWithText(FilterChip, 'Registrar');
      await _tap(tester, registrarFilter);
      expect(find.text('Later Registrar'), findsOneWidget);
      expect(find.text('Signatory 0'), findsNothing);
      await tester.enterText(find.byType(TextFormField), 'missing');
      await tester.pumpAndSettle();
      expect(find.text('No matching staff'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), '');
      await tester.pumpAndSettle();
      await _tap(tester, find.widgetWithText(FilterChip, 'Inactive'));
      expect(find.text('Inactive Signatory'), findsOneWidget);
      await _tap(tester, find.text('Inactive Signatory'));
      expect(find.text('Reactivate'), findsOneWidget);
      expect(
        tester
            .widget<ListTile>(
              find.widgetWithText(ListTile, 'Reset password / resend invite'),
            )
            .onTap,
        isNull,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await _tap(tester, find.widgetWithText(FilterChip, 'All'));
      await tester.enterText(find.byType(TextFormField), 'Accountant');
      await tester.pumpAndSettle();
      expect(find.text('Signatory 0'), findsOneWidget);
      await _tap(tester, find.text('Signatory 0'));
      await _tap(tester, find.widgetWithText(ListTile, 'Reassign position'));
      expect(find.text('Position handover'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(directory.reassignments, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Create action collapses on scrolling and is limited to Staff', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final directory = _Directory()
      ..staff = List.generate(
        25,
        (i) => testProfile(id: '$i', name: 'Staff $i'),
      );
    final auth = FakeAuthRepository(
      profile: testProfile(role: StaffRole.admin),
      signedIn: true,
    );
    addTearDown(auth.events.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          adminRepositoryProvider.overrideWithValue(directory),
        ],
        child: const ClearanceApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FloatingActionButton>(find.byType(FloatingActionButton))
          .isExtended,
      isTrue,
    );
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FloatingActionButton>(find.byType(FloatingActionButton))
          .isExtended,
      isFalse,
    );
    await tester.drag(find.byType(ListView), const Offset(0, 200));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FloatingActionButton>(find.byType(FloatingActionButton))
          .isExtended,
      isTrue,
    );
    await _tap(tester, _tab('Positions'));
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets(
    'Pending shows real totals, timing, overdue filter, and own history',
    (tester) async {
      final now = DateTime.utc(2026, 11, 9, 2);
      final request = FakeStaffRepository().request;
      request.data['clearance_approvals'][1]['became_actionable_at'] =
          '2026-11-04T02:00:00Z';
      final history = _History();
      final auth = FakeAuthRepository(profile: testProfile(), signedIn: true);
      addTearDown(auth.events.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(auth),
            pendingRequestsProvider(0).overrideWith((ref) async => [request]),
            queueNowProvider.overrideWithValue(now),
            staffHistoryRepositoryProvider.overrideWithValue(history),
          ],
          child: const ClearanceApp(),
        ),
      );
      await tester.pumpAndSettle();
      final figures = tester
          .widget<SummaryStrip>(find.byType(SummaryStrip))
          .figures;
      expect(figures.map((figure) => figure.value), ['1', '1', '3']);
      expect(find.text('Waiting 5d'), findsOneWidget);
      expect(find.textContaining('Birthdate'), findsNothing);
      await _tap(tester, find.widgetWithText(FilterChip, 'Overdue'));
      expect(find.text('Test Student'), findsOneWidget);
      await _tap(tester, find.widgetWithText(FilterChip, 'Shiftees'));
      expect(find.text('No matching requests'), findsOneWidget);
      await _tap(tester, _tab('History'));
      expect(find.text('Past Student'), findsOneWidget);
      expect(
        find.text('Nov 9, 2026'),
        findsOneWidget,
      ); // Philippines date, past UTC midnight.
      await _tap(tester, find.text('Past Student'));
      expect(find.text('Documents checked.'), findsOneWidget);
      expect(find.text('EVSU-HISTORY'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await _tap(tester, find.widgetWithText(FilterChip, 'Rejected'));
      expect(find.text('No matching decisions'), findsOneWidget);
      expect(history.queries.last.action, 'rejected');
      await _tap(tester, find.widgetWithText(FilterChip, 'All'));
      await tester.enterText(find.byType(TextFormField), 'missing');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(history.queries.last.search, 'missing');
      expect(find.text('No matching decisions'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test('Overdue uses the actionable step timestamp and includes weekends', () {
    final request = FakeStaffRepository().request;
    final step = request.data['clearance_approvals'][1];
    step['became_actionable_at'] = '2026-11-04T02:00:00Z';
    final boundary = DateTime.utc(2026, 11, 9, 2);
    expect(
      isOverdue(
        request,
        boundary.subtract(const Duration(seconds: 1)),
        const Duration(days: 5),
      ),
      isFalse,
    );
    expect(isOverdue(request, boundary, const Duration(days: 5)), isTrue);
    expect(waitingLabel(request, boundary), 'Waiting 5d');
    step.remove('became_actionable_at');
    expect(isOverdue(request, boundary, const Duration(days: 5)), isFalse);
    expect(waitingLabel(request, boundary), 'Waiting time unavailable');
    step['became_actionable_at'] = '2026-11-10T02:00:00Z';
    expect(waitingTime(request, boundary), Duration.zero);
  });
}
