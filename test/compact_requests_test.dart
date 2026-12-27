import 'package:evsu_clearance/core/data/approval_repository.dart';
import 'support/workflow_approvals.dart';
import 'package:evsu_clearance/requests/data/request_detail_repository.dart';
import 'package:evsu_clearance/analytics/data/analytics_repository.dart';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:evsu_clearance/app.dart';
import 'package:evsu_clearance/core/widgets/csv_export_button.dart';
import 'package:evsu_clearance/registrar/data/registrar_repository.dart';
import 'package:evsu_clearance/requests/presentation/request_row.dart';
import 'package:evsu_clearance/requests/presentation/request_list_data.dart';
import 'package:evsu_clearance/core/widgets/list_filter_chips.dart';
import 'package:evsu_clearance/requests/presentation/registrar_queue_timing.dart';
import 'package:evsu_clearance/requests/data/request_list_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/fake_repositories.dart';
import 'support/request_terms.dart';
import 'registrar_flow_test.dart' show FakeRegistrarRepository;
import 'registrar_final_test.dart'
    show FakeFinalRepository, FakeFinalRejectionRepository;

Future<void> open(
  WidgetTester tester,
  FakeRegistrarRepository verify,
  FakeFinalRepository finalRepo,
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
              (await ref
                      .watch(registrarRepositoryProvider)
                      .loadSubmitted(
                        id,
                        status: id == 'final-1'
                            ? 'awaiting_final_confirmation'
                            : 'submitted',
                      ))
                  ?.data,
        ),
        authRepositoryProvider.overrideWithValue(auth),
        analyticsRepositoryProvider.overrideWithValue(RequestTerms()),
        registrarRepositoryProvider.overrideWithValue(verify),
        registrarFinalRepositoryProvider.overrideWithValue(finalRepo),
        requestProgramCodesProvider.overrideWith(
          (ref) async => {'Test Program': 'BSEE'},
        ),
      ],
      child: const ClearanceApp(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  test(
    'Registrar timing uses the current queue and calendar-day threshold',
    () {
      final now = DateTime(2026, 11, 12, 0, 10);
      final submitted = RequestListRow({
        'status': 'submitted',
        'submitted_at': now
            .subtract(const Duration(hours: 3))
            .toIso8601String(),
      });
      final confirm = RequestListRow({
        'status': 'awaiting_final_confirmation',
        'submitted_at': '2026-10-01T00:00:00',
        'ready_at': now.subtract(const Duration(minutes: 30)).toIso8601String(),
      });
      expect(
        registrarWaitingLabel(registrarActionableAt(submitted), now),
        '3 hours',
      );
      expect(
        registrarWaitingLabel(registrarActionableAt(confirm), now),
        'Today',
      );
      expect(compareRegistrarQueueRows(submitted, confirm), lessThan(0));
      confirm.data['became_actionable_at'] = '2026-11-07T23:50:00';
      expect(
        registrarQueueOverdue(registrarActionableAt(confirm), now),
        isTrue,
      );
      expect(registrarQueueOverdue(DateTime(2026, 11, 8), now), isFalse);
      expect(
        registrarWaitingLabel(now.subtract(const Duration(days: 2)), now),
        '2 days',
      );
      expect(
        registrarWaitingLabel(now.subtract(const Duration(hours: 1)), now),
        '1 hour',
      );
      expect(
        registrarWaitingLabel(now.add(const Duration(hours: 1)), now),
        'Today',
      );
      expect(registrarQueueOverdue(null, now), isFalse);
    },
  );

  testWidgets(
    'Compact verify row hides private fields and opens confirmed fixed actions',
    (tester) async {
      final repo = FakeRegistrarRepository();
      await open(tester, repo, FakeFinalRepository());
      expect(find.byType(RequestRow), findsOneWidget);
      expect(find.byType(ListFilterChips<String>), findsNothing);
      expect(find.text('To verify'), findsNothing);
      expect(
        tester.widget<RequestRow>(find.byType(RequestRow)).waitingLabel,
        isNotNull,
      );
      expect(
        find.textContaining('BSEE · Graduated', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Test Program'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(RequestRow),
          matching: find.byType(Chip),
        ),
        findsNothing,
      );
      expect(tester.getSize(find.byType(TextFormField)).height, 40);
      expect(find.text('Jan 2, 2000'), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Verify'), findsNothing);
      expect(find.byTooltip('Export CSV'), findsOneWidget);
      expect(
        find.textContaining('1 request', findRichText: true),
        findsOneWidget,
      );
      expect(
        tester.getSize(find.byType(RequestRow)).height,
        lessThanOrEqualTo(72),
      );
      await tap(tester, find.byType(RequestRow));
      expect(find.text('Jan 2, 2000'), findsNothing);
      await tap(tester, find.widgetWithText(FilledButton, 'Verify'));
      await tap(tester, find.text('Cancel'));
      expect(repo.verifications, 0);
      await tap(tester, find.widgetWithText(FilledButton, 'Verify'));
      await tap(
        tester,
        find.descendant(of: find.byType(Dialog), matching: find.text('Verify')),
      );
      expect(repo.verifications, 1);
      expect(find.text('No matching requests'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Search, term filter, result count and CSV agree', (
    tester,
  ) async {
    await open(tester, FakeRegistrarRepository(), FakeFinalRepository());
    await tester.enterText(find.byType(TextFormField), '2026-001');
    await tester.pumpAndSettle();
    expect(find.byType(RequestRow), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'missing');
    await tester.pumpAndSettle();
    expect(
      find.textContaining('0 requests', findRichText: true),
      findsOneWidget,
    );
    final csv = await tester
        .widget<CsvExportButton>(find.byType(CsvExportButton))
        .load();
    expect(csv, isNot(contains('EVSU-ABC23456')));
    await tap(tester, find.byTooltip('Clear search'));
    await tap(tester, find.byTooltip('Filter requests'));
    await tap(tester, find.text('Test Term'));
    await tap(tester, find.text('Old Term'));
    await tap(tester, find.text('Apply filters'));
    expect(
      find.textContaining('0 requests', findRichText: true),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Student type filter applies to rows and CSV and resets', (
    tester,
  ) async {
    await open(tester, FakeRegistrarRepository(), FakeFinalRepository());
    await tap(tester, find.byTooltip('Filter requests'));
    await tap(tester, find.text('All student types'));
    await tap(tester, find.text('Shiftee'));
    await tap(tester, find.text('Apply filters'));
    expect(find.byType(RequestRow), findsNothing);
    final csv = await tester
        .widget<CsvExportButton>(find.byType(CsvExportButton))
        .load();
    expect(csv, isNot(contains('EVSU-ABC23456')));
    await tap(tester, find.byTooltip('Filter requests'));
    await tap(tester, find.text('Reset filters'));
    await tap(tester, find.text('Apply filters'));
    expect(find.byType(RequestRow), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Final detail confirms completion and requires rejection review consent',
    (tester) async {
      final repo = FakeFinalRepository();
      await open(tester, FakeRegistrarRepository(), repo);
      await tap(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Confirm'),
        ),
      );
      // Use the same protected review lookup as the rejection flow.
      expect(find.byType(ListFilterChips<String>), findsNothing);
      expect(find.text('To confirm'), findsNothing);
      expect(
        tester.widget<RequestRow>(find.byType(RequestRow)).waitingLabel,
        isNotNull,
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(RequestRow)),
      );
      container.updateOverrides([
        approvalRepositoryProvider.overrideWith(
          (ref) => WorkflowApprovals(ref),
        ),
        requestDetailProvider.overrideWith(
          (ref, id) async =>
              (await ref
                      .watch(registrarRepositoryProvider)
                      .loadSubmitted(
                        id,
                        status: id == 'final-1'
                            ? 'awaiting_final_confirmation'
                            : 'submitted',
                      ))
                  ?.data,
        ),
        authRepositoryProvider.overrideWithValue(
          container.read(authRepositoryProvider),
        ),
        analyticsRepositoryProvider.overrideWithValue(RequestTerms()),
        registrarRepositoryProvider.overrideWithValue(
          FakeFinalRejectionRepository(repo),
        ),
        registrarFinalRepositoryProvider.overrideWithValue(repo),
        requestProgramCodesProvider.overrideWith(
          (ref) async => {'Test Program': 'BSEE'},
        ),
      ]);
      await tester.pumpAndSettle();
      await tap(tester, find.byType(RequestRow));
      await tap(tester, find.widgetWithText(OutlinedButton, 'Reject'));
      await tap(tester, find.text('Cancel'));
      expect(repo.ready, isTrue);
      await tap(tester, find.widgetWithText(FilledButton, 'Confirm'));
      await tap(tester, find.text('Cancel'));
      expect(repo.confirmations, 0);
      await tap(tester, find.widgetWithText(FilledButton, 'Confirm'));
      await tap(
        tester,
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Confirm'),
        ),
      );
      expect(repo.confirmations, 1);
      expect(find.text('No matching requests'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
