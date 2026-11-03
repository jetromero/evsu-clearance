import 'dart:async';

import 'package:evsu_clearance/analytics/data/analytics_csv.dart';
import 'package:evsu_clearance/analytics/data/analytics_repository.dart';
import 'package:evsu_clearance/auth/application/auth_controller.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:evsu_clearance/core/theme/app_theme.dart';
import 'package:evsu_clearance/core/utils/csv_export.dart';
import 'package:evsu_clearance/core/widgets/csv_export_button.dart';
import 'package:evsu_clearance/requests/data/request_list_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_repositories.dart';

void main() {
  test('CSV preserves commas, quotes, newlines, Unicode and empty cells', () {
    expect(
      encodeCsv([
        ['Name', 'Remarks', 'Empty'],
        ['Peña, Ana', 'Said "yes"\nNext line', null],
      ]),
      '\uFEFF"Name","Remarks","Empty"\r\n'
      '"Peña, Ana","Said ""yes""\nNext line",""\r\n',
    );
  });

  test('CSV neutralizes formulas, including after leading whitespace', () {
    final csv = encodeCsv([
      ['=HYPERLINK("bad")', ' +SUM(1)', '-1', '@SUM(1)', '\tformula'],
    ]);
    expect(csv, contains('"\'=HYPERLINK(""bad"")"'));
    for (final value in [' +SUM(1)', '-1', '@SUM(1)', '\tformula']) {
      expect(csv, contains('"\'$value"'));
    }
  });

  test('Analytics CSV includes selected term and all three breakdowns', () {
    final csv = analyticsCsv(
      {'term_name': 'Term A', 'shiftees': 4, 'transferees': 2},
      const AnalyticsData(
        programs: [
          {
            'program_code': 'BSIT',
            'program_name': 'IT',
            'shiftees': 4,
            'transferees': 2,
          },
        ],
        reasons: [
          {'reason_label': 'Financial Difficulties', 'request_count': 6},
        ],
        destinations: [
          {
            'source_code': 'BSIT',
            'source_name': 'IT',
            'destination_code': 'BSED',
            'destination_name': 'Education',
            'destination_department': 'Teacher Education',
            'request_count': 4,
          },
        ],
      ),
    );
    expect(csv, contains('"Term A","Term totals"'));
    expect(csv, contains('"Term A","Program","BSIT"'));
    expect(csv, contains('"Financial Difficulties"'));
    expect(csv, contains('"BSED","Education","Teacher Education","4"'));
    expect(csv.split('\r\n').where((line) => line.isNotEmpty).length, 5);
  });

  test(
    'Request CSV includes reference, status and readable completion date',
    () {
      final csv = requestsCsv('Term A', [
        const RequestListRow({
          'reference_code': 'EVSU-12345678',
          'student_id': '2026-001',
          'student_name': 'Ana',
          'programs': {'name': 'IT'},
          'status': 'completed',
          'student_type_code': 'graduating',
          'submitted_at': '2026-10-20',
          'completed_at': '2026-10-28',
        }),
      ]);
      expect(csv, contains('"EVSU-12345678","2026-001","Ana","IT"'));
      expect(csv, contains('"Completed","Oct 20, 2026","Oct 28, 2026"'));
      expect(csv, isNot(contains('Birthdate')));
      expect(requestsCsv('Term A', []), contains('"Reference code"'));
    },
  );

  test('Only executives can open request lists', () {
    for (final role in StaffRole.values) {
      final state = AccessState(
        AccessStatus.ready,
        profile: testProfile(role: role),
      );
      expect(
        accessRedirect(state, '/requests'),
        role == StaffRole.staff ? '/staff' : null,
      );
    }
    expect(
      accessRedirect(const AccessState(AccessStatus.signedOut), '/requests'),
      '/auth/login',
    );
  });

  testWidgets('Export prevents double taps and offers retry after a failure', (
    tester,
  ) async {
    final pending = Completer<String>();
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: CsvExportButton(
            filename: 'test.csv',
            load: () {
              calls++;
              return pending.future;
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Export CSV'));
    await tester.pump();
    expect(find.text('Exporting...'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.text('Exporting...'));
    expect(calls, 1);
    pending.completeError(Exception('Offline'));
    await tester.pumpAndSettle();
    expect(find.text('Retry CSV export'), findsOneWidget);
    expect(find.textContaining('Could not export'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
