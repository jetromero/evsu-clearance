import 'package:evsu_clearance/analytics/data/analytics_repository.dart';
import 'package:evsu_clearance/auth/application/auth_controller.dart';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:evsu_clearance/core/theme/app_theme.dart';
import 'package:evsu_clearance/core/widgets/csv_export_button.dart';
import 'package:evsu_clearance/requests/data/request_list_repository.dart';
import 'package:evsu_clearance/requests/presentation/request_list_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/fake_repositories.dart';

class _Terms implements AnalyticsRepository {
  @override
  Future<List<AnalyticsRow>> terms() async => [
    {'academic_term_id': 'new', 'term_name': 'Current term'},
    {'academic_term_id': 'old', 'term_name': 'Previous term'},
  ];
  @override
  Future<AnalyticsData> load(String termId) async =>
      const AnalyticsData(programs: [], reasons: [], destinations: []);
}

class _Requests implements RequestListRepository {
  final loaded = <(String, int)>[];
  bool fail = false;
  @override
  Future<List<RequestListRow>> page(String termId, int page) async {
    loaded.add((termId, page));
    if (fail) throw Exception('Offline');
    if (termId == 'old' || page > 1) return [];
    return List.generate(page == 0 ? requestListPageSize : 1, (index) {
      final number = page * requestListPageSize + index;
      return RequestListRow({
        'reference_code': 'REF-$number',
        'student_name': 'Student $number',
        'student_id': 'ID-$number',
        'programs': {'name': 'IT'},
        'status': number == 100 ? 'completed' : 'submitted',
        'student_type_code': 'graduating',
        'submitted_at': '2026-10-20',
      });
    });
  }
}

void main() {
  test(
    'Request provider denies signatories before calling repository',
    () async {
      final auth = FakeAuthRepository(profile: testProfile(), signedIn: true);
      final repo = _Requests();
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          requestListRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(auth.events.close);
      await container.read(authControllerProvider.notifier).refresh();
      final provider = requestListProvider((termId: 'new', page: 0));
      container.listen(provider, (_, _) {});
      await expectLater(
        container.read(provider.future),
        throwsA(isA<Exception>()),
      );
      expect(repo.loaded, isEmpty);
    },
  );

  for (final role in [StaffRole.admin, StaffRole.registrar]) {
    testWidgets(
      '${role.name} request export includes later pages and respects term filter',
      (tester) async {
        final auth = FakeAuthRepository(
          profile: testProfile(role: role),
          signedIn: true,
        );
        final repo = _Requests();
        addTearDown(auth.events.close);
        final router = GoRouter(
          routes: [
            GoRoute(path: '/', builder: (_, _) => const RequestListScreen()),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(auth),
              analyticsRepositoryProvider.overrideWithValue(_Terms()),
              requestListRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp.router(
              theme: AppTheme.light,
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('REF-0', findRichText: true),
          findsOneWidget,
        );
        final button = tester.widget<CsvExportButton>(
          find.byType(CsvExportButton),
        );
        // Exercise the real export loader without opening an OS sheet in a widget test.
        final csv = await button.load();
        expect(repo.loaded, contains(('new', 1)));
        expect(csv, contains('"REF-100"'));
        expect(csv, contains('"Completed"'));
        expect(csv.split('\r\n').where((line) => line.isNotEmpty).length, 102);
        // A match beyond the original first page remains searchable.
        await tester.enterText(find.byType(TextFormField), 'ID-100');
        await tester.pumpAndSettle();
        expect(
          find.textContaining('REF-100', findRichText: true),
          findsOneWidget,
        );
        expect(
          find.textContaining('1 request', findRichText: true),
          findsOneWidget,
        );
        final filteredCsv = await tester
            .widget<CsvExportButton>(find.byType(CsvExportButton))
            .load();
        expect(filteredCsv, contains('"REF-100"'));
        expect(filteredCsv, isNot(contains('"REF-0"')));
        await tester.tap(find.byTooltip('Clear search'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilterChip, 'Completed'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('1 request', findRichText: true),
          findsOneWidget,
        );
        expect(
          find.textContaining('REF-100', findRichText: true),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip('Filter requests'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Current term'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Previous term'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Apply filters'));
        await tester.pumpAndSettle();
        expect(find.text('No matching requests'), findsOneWidget);
        final emptyCsv = await tester
            .widget<CsvExportButton>(find.byType(CsvExportButton))
            .load();
        expect(emptyCsv, isNot(contains('REF-')));
        expect(tester.takeException(), isNull);
      },
    );
  }
}
