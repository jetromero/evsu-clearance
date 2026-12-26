import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:evsu_clearance/admin/presentation/request_setup_screen.dart';
import 'package:evsu_clearance/admin/presentation/setup_management_screen.dart';
import 'package:evsu_clearance/admin/presentation/admin_home_screen.dart';
import 'package:evsu_clearance/admin/data/admin_repository.dart';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:evsu_clearance/core/config/supabase_provider.dart';
import 'package:evsu_clearance/core/network/offline_provider.dart';
import 'package:evsu_clearance/core/theme/app_theme.dart';
import 'package:evsu_clearance/core/widgets/design_widgets.dart';
import 'package:evsu_clearance/core/widgets/responsive_layout.dart';
import 'package:evsu_clearance/core/widgets/list_filter_chips.dart';
import 'package:evsu_clearance/core/widgets/primary_button.dart';
import 'package:evsu_clearance/requests/data/request_detail_repository.dart';
import 'package:evsu_clearance/requests/data/request_list_repository.dart';
import 'package:evsu_clearance/requests/presentation/request_list_data.dart';
import 'package:evsu_clearance/requests/presentation/request_list_screen.dart';
import 'package:evsu_clearance/analytics/data/analytics_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'support/fake_repositories.dart';

void main() {
  void viewport(WidgetTester tester, double width) {
    tester.view.physicalSize = Size(width, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets(
    'Staff desktop has aligned headers, status indicators and More actions',
    (tester) async {
      viewport(tester, 1440);
      final auth = FakeAuthRepository(
        profile: testProfile(role: StaffRole.admin),
        signedIn: true,
      );
      addTearDown(auth.events.close);
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const AdminHomeScreen()),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(auth),
            adminRepositoryProvider.overrideWithValue(FakeAdminRepository()),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Staff accounts'), findsNothing);
      expect(find.text('Search name or email'), findsOneWidget);
      expect(find.byType(StatusIndicator), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Name')).dx,
        tester.getTopLeft(find.text('Test Staff')).dx,
      );
      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
      expect(find.text('Deactivate'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Requests use six columns, full reference, status widget and selected row at desktop widths',
    (tester) async {
      viewport(tester, 1400);
      final auth = FakeAuthRepository(
        profile: testProfile(role: StaffRole.admin),
        signedIn: true,
      );
      addTearDown(auth.events.close);
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const RequestListScreen()),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            authRepositoryProvider.overrideWithValue(auth),
            analyticsTermsProvider.overrideWith(
              (ref) async => [
                {'academic_term_id': 'term', 'term_name': 'Test term'},
              ],
            ),
            requestProgramCodesProvider.overrideWith(
              (ref) async => {'Test Program': 'BSIT'},
            ),
            executiveRequestsProvider.overrideWith(
              (ref, filter) async => [
                RequestListRow({
                  'id': 'request',
                  'student_name': 'Synthetic Student',
                  'student_id': 'AUDIT',
                  'reference_code': 'EVSU-ABCD-EFGH-JKLM',
                  'status': 'submitted',
                  'programs': {'name': 'Test Program'},
                  'student_type_code': 'graduating',
                  'submitted_at': '2026-12-26',
                }),
              ],
            ),
            requestDetailProvider.overrideWith((ref, id) async => null),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final width in [1040.0, 1200.0, 1600.0, 1920.0]) {
        tester.view.physicalSize = Size(width, 1000);
        await tester.pumpAndSettle();
        final table = tester.widget<AppDataTable>(find.byType(AppDataTable));
        expect(table.headers, [
          'Student',
          'Reference',
          'Program',
          'Type',
          'Status',
          'Submitted',
        ]);
        expect(table.columnWidths[1], greaterThanOrEqualTo(170));
        expect(find.text('submitted'), findsNothing);
        expect(find.text('EVSU-ABCD-EFGH-JKLM'), findsOneWidget);
        expect(find.byType(StatusIndicator), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(ListFilterChips<String>),
            matching: find.byType(Wrap),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull, reason: 'width $width');
      }
      await tester.tap(find.text('Synthetic Student'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<AppDataTable>(find.byType(AppDataTable)).selectedRow,
        0,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Setup desktop groups include all eight destinations', (
    tester,
  ) async {
    viewport(tester, 1440);
    final auth = FakeAuthRepository(
      profile: testProfile(role: StaffRole.admin),
      signedIn: true,
    );
    addTearDown(auth.events.close);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const RequestSetupScreen()),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(auth)],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    for (final text in [
      'People and flow',
      'Request form',
      'Rules',
      'Positions and step order',
      'Delegations',
      'Document types',
      'Purposes',
      'Terms and privacy text',
      'Hold types',
      'Allowed email domains',
      'Settings',
    ]) {
      expect(find.text(text), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Domains desktop form is 640 wide with helper text and natural Save width',
    (tester) async {
      viewport(tester, 1440);
      final transport = MockClient(
        (req) async => http.Response(
          jsonEncode([
            {
              'key': 'allowed_student_email_domains',
              'value': ['evsu.edu.ph'],
            },
            {
              'key': 'allowed_staff_email_domains',
              'value': ['evsu.edu.ph'],
            },
            {'key': 'student_email_policy', 'value': 'any_verified'},
          ]),
          200,
          headers: {'content-type': 'application/json'},
          request: req,
        ),
      );
      final db = (await tester.runAsync(
        () async => SupabaseClient(
          'https://test.example.invalid',
          'test-public-key',
          httpClient: transport,
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      ))!;

      final auth = FakeAuthRepository(
        profile: testProfile(role: StaffRole.admin),
        signedIn: true,
      );
      addTearDown(auth.events.close);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const SetupManagementScreen(section: 'domains'),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(auth),
            supabaseClientProvider.overrideWithValue(db),
            offlineProvider.overrideWith((ref) => Stream.value(false)),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Allowed student email domains'),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((w) => w.data)
            .join(' / '),
      );
      expect(find.text('Allowed staff email domains'), findsOneWidget);
      expect(
        find.text(
          'Students must verify their email with a code under either policy.',
        ),
        findsOneWidget,
      );
      expect(tester.getSize(find.byType(Form)).width, 640);
      expect(tester.getTopLeft(find.byType(Form)).dx, 16);
      expect(tester.getSize(find.byType(PrimaryButton)).width, lessThan(200));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(db.dispose);
    },
  );
}
