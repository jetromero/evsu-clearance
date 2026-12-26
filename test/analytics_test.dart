import 'dart:async';

import 'package:evsu_clearance/analytics/data/analytics_repository.dart';
import 'package:evsu_clearance/analytics/presentation/analytics_screen.dart';
import 'package:evsu_clearance/auth/application/auth_controller.dart';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:evsu_clearance/core/theme/app_theme.dart';
import 'package:evsu_clearance/core/utils/app_error.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:evsu_clearance/core/widgets/app_select_field.dart';
import 'package:evsu_clearance/core/widgets/csv_export_button.dart';

import 'support/fake_repositories.dart';

class FakeAnalyticsRepository implements AnalyticsRepository {
  final loaded = <String>[];
  bool fail = false;
  int shiftees = 2;
  Completer<AnalyticsData>? pending;

  @override
  Future<List<AnalyticsRow>> terms() async => [
    {
      'academic_term_id': 'new',
      'term_name': 'New term',
      'shiftees': 2,
      'transferees': 1,
    },
    {
      'academic_term_id': 'old',
      'term_name': 'Old term',
      'shiftees': 0,
      'transferees': 0,
    },
  ];

  @override
  Future<AnalyticsData> load(String termId) async {
    loaded.add(termId);
    if (pending != null) return pending!.future;
    if (fail) throw const AppException('Analytics unavailable');
    if (termId == 'old') {
      return const AnalyticsData(programs: [], reasons: [], destinations: []);
    }
    return AnalyticsData(
      programs: [
        {
          'program_code': 'BSIT',
          'program_name': 'Information Technology',
          'shiftees': shiftees,
          'transferees': 1,
        },
      ],
      reasons: [
        {'reason_label': 'Financial Difficulties', 'request_count': 3},
      ],
      destinations: [
        {
          'source_code': 'BSIT',
          'source_name': 'Information Technology',
          'destination_code': 'BSCE',
          'destination_name': 'Civil Engineering',
          'destination_department': 'Engineering',
          'request_count': 2,
        },
      ],
    );
  }
}

Future<void> openDashboard(
  WidgetTester tester,
  FakeAnalyticsRepository repository,
) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final auth = FakeAuthRepository(
    profile: testProfile(role: StaffRole.admin),
    signedIn: true,
  );
  addTearDown(auth.events.close);
  final router = GoRouter(
    routes: [GoRoute(path: '/', builder: (_, _) => const AnalyticsScreen())],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        analyticsRepositoryProvider.overrideWithValue(repository),
      ],
      child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Desktop analytics uses compact toolbar and refresh without touch wording',
    (tester) async {
      final repo = FakeAnalyticsRepository();
      await openDashboard(tester, repo);
      tester.view.physicalSize = const Size(1440, 1000);
      await tester.pumpAndSettle();
      expect(find.textContaining('Pull down'), findsNothing);
      expect(find.byTooltip('Refresh'), findsOneWidget);
      expect(tester.getSize(find.byType(AppSelectField<String>)).width, 320);
      expect(
        tester.widget<CsvExportButton>(find.byType(CsvExportButton)).compact,
        isTrue,
      );
      expect(tester.getSize(find.byType(CsvExportButton)).width, lessThan(250));
      final loads = repo.loaded.length;
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      expect(repo.loaded.length, greaterThan(loads));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Two requests show the small-sample message instead of charts', (
    tester,
  ) async {
    final repo = FakeAnalyticsRepository()..shiftees = 1;
    await openDashboard(tester, repo);
    expect(find.text('Not enough data yet'), findsOneWidget);
    expect(find.byType(BarChart), findsNothing);
    expect(find.byType(BarChart), findsNothing);
    expect(find.text('Export CSV'), findsOneWidget);
  });
  test(
    'Only Admin and Registrar routes allow analytics, with password gates',
    () {
      for (final role in StaffRole.values) {
        expect(
          accessRedirect(
            AccessState(AccessStatus.ready, profile: testProfile(role: role)),
            '/analytics',
          ),
          role == StaffRole.staff ? '/staff' : null,
        );
        expect(
          accessRedirect(
            AccessState(
              AccessStatus.ready,
              profile: testProfile(role: role, mustChange: true),
            ),
            '/analytics',
          ),
          '/auth/change-password',
        );
      }
      expect(
        accessRedirect(const AccessState(AccessStatus.signedOut), '/analytics'),
        '/auth/login',
      );
    },
  );

  test('Providers deny signatories before reading any summaries', () async {
    final auth = FakeAuthRepository(profile: testProfile(), signedIn: true);
    final repo = FakeAnalyticsRepository();
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        analyticsRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(auth.events.close);
    await container.read(authControllerProvider.notifier).refresh();
    await expectLater(
      container.read(analyticsDataProvider('new').future),
      throwsA(isA<AppException>()),
    );
    expect(repo.loaded, isEmpty);
  });

  testWidgets(
    'Term selection replaces charts with the selected term empty state',
    (tester) async {
      final repo = FakeAnalyticsRepository();
      await openDashboard(tester, repo);
      expect(find.byType(BarChart), findsNWidgets(2));
      await tester.ensureVisible(find.byType(BarChart).last);
      await tester.pumpAndSettle();
      expect(find.byType(BarChart).last, findsOneWidget);
      await tester.ensureVisible(find.byType(DataTable));
      await tester.pumpAndSettle();
      expect(find.text('BSCE\nCivil Engineering'), findsOneWidget);
      await tester.ensureVisible(find.text('New term').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('New term').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Old term'));
      await tester.pumpAndSettle();
      expect(repo.loaded.last, 'old');
      expect(find.text('Not enough data yet'), findsOneWidget);
      expect(find.byType(BarChart), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Failed load offers Retry and recovers', (tester) async {
    final repo = FakeAnalyticsRepository()..fail = true;
    await openDashboard(tester, repo);
    expect(find.text('Analytics unavailable'), findsOneWidget);
    repo.fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(BarChart), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
