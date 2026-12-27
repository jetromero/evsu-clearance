import 'package:evsu_clearance/admin/data/admin_repository.dart';
import 'package:evsu_clearance/analytics/data/analytics_repository.dart';
import 'package:evsu_clearance/app.dart';
import 'package:evsu_clearance/auth/application/auth_controller.dart';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:evsu_clearance/core/navigation/queue_counts.dart';
import 'package:evsu_clearance/core/widgets/app_select_field.dart';
import 'package:evsu_clearance/core/widgets/evsu_logo.dart';
import 'package:evsu_clearance/registrar/data/registrar_repository.dart';
import 'package:evsu_clearance/staff/data/staff_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_repositories.dart';
import 'package:evsu_clearance/core/widgets/responsive_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:go_router/go_router.dart';

Finder tab(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

Future<void> selectTab(WidgetTester tester, String label) async {
  await tester.tap(tab(label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Desktop shell owns one persistent collapsible rail on nested and pushed pages',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await RailPreferences.load();
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = FakeAuthRepository(
        profile: testProfile(role: StaffRole.admin),
        signedIn: true,
      );
      addTearDown(auth.events.close);
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            authRepositoryProvider.overrideWithValue(auth),
            adminRepositoryProvider.overrideWithValue(FakeAdminRepository()),
          ],
          child: const ClearanceApp(initialLocation: '/admin/reassign/domains'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SideNavRail), findsOneWidget);
      expect(find.text('Setup / Allowed email domains'), findsOneWidget);
      expect(find.byTooltip('Account'), findsOneWidget);
      expect(tester.getSize(find.byType(SideNavRail)).width, 240);
      await tester.tap(find.byTooltip('Collapse navigation'));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(SideNavRail)).width, 72);
      expect(find.byTooltip('Setup'), findsOneWidget);
      expect(
        (await SharedPreferences.getInstance()).getBool(
          'desktop_rail_collapsed',
        ),
        true,
      );
      final router = GoRouter.of(tester.element(find.byType(SideNavRail)));
      final railState = tester.state(find.byType(SideNavRail));
      expect(
        router.routeInformationProvider.value.uri.path,
        '/admin/setup/domains',
      );
      router.push('/notifications');
      await tester.pumpAndSettle();
      expect(find.byType(SideNavRail), findsOneWidget);
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.byTooltip('Account'), findsOneWidget);
      expect(tester.getSize(find.byType(SideNavRail)).width, 72);
      expect(tester.state(find.byType(SideNavRail)), same(railState));
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('Setup / Allowed email domains'), findsOneWidget);
      expect(tester.state(find.byType(SideNavRail)), same(railState));
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/admin/setup');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  for (final role in StaffRole.values) {
    testWidgets('${role.label} has the specified tabs and an account sheet', (
      tester,
    ) async {
      final auth = FakeAuthRepository(
        profile: testProfile(role: role),
        signedIn: true,
      );
      addTearDown(auth.events.close);
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            authRepositoryProvider.overrideWithValue(auth),
            adminRepositoryProvider.overrideWithValue(FakeAdminRepository()),
            registrarQueueProvider(0).overrideWith((ref) async => []),
            registrarFinalQueueProvider(0).overrideWith((ref) async => []),
            pendingRequestsProvider(0).overrideWith((ref) async => []),
            analyticsTermsProvider.overrideWith((ref) async => []),
          ],
          child: const ClearanceApp(),
        ),
      );
      await tester.pumpAndSettle();
      final labels = switch (role) {
        StaffRole.admin => ['Staff', 'Requests', 'Analytics', 'Setup'],
        StaffRole.registrar => ['Verify', 'Confirm', 'Requests', 'Analytics'],
        StaffRole.staff => ['Pending', 'History'],
      };
      expect(
        tester
            .widgetList<NavigationDestination>(
              find.byType(NavigationDestination),
            )
            .map((d) => d.label),
        labels,
      );
      for (final label in labels) {
        await selectTab(tester, label);
        expect(
          find.byType(EvsuLogo),
          role == StaffRole.admin ? findsOneWidget : findsNothing,
        );
        expect(find.byIcon(Icons.refresh), findsNothing);
        expect(find.byTooltip('Back'), findsNothing);
        expect(find.byTooltip('Account'), findsOneWidget);
      }
      await tester.tap(find.byTooltip('Account'));
      await tester.pumpAndSettle();
      expect(find.text('Test Staff'), findsOneWidget);
      expect(find.text(role.label), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Log out'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Positions form is preserved across tab switches', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      profile: testProfile(role: StaffRole.admin),
      signedIn: true,
    );
    addTearDown(auth.events.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          adminRepositoryProvider.overrideWithValue(FakeAdminRepository()),
        ],
        child: const ClearanceApp(),
      ),
    );
    await tester.pumpAndSettle();
    await selectTab(tester, 'Setup');
    await tester.tap(find.widgetWithText(ListTile, 'Positions and step order'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is AppSelectField && w.label == 'Position',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accountant Designate').last);
    await tester.pumpAndSettle();
    await selectTab(tester, 'Staff');
    await selectTab(tester, 'Setup');
    expect(find.text('Accountant Designate'), findsOneWidget);
    expect(find.text('Current holders: Test Staff'), findsOneWidget);
    expect(find.text('Discard changes?'), findsNothing);
  });

  testWidgets('Pending badge counts later pages and refreshes from the list', (
    tester,
  ) async {
    final auth = FakeAuthRepository(profile: testProfile(), signedIn: true);
    addTearDown(auth.events.close);
    var total = 28;
    var loads = 0;
    final row = StaffRequest({
      'student_name': 'Test Student',
      'student_id': '2026-001',
      'programs': {'name': 'Test Program'},
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          pendingRequestsProvider.overrideWith((ref, page) async {
            loads++;
            final remaining = (total - page * pendingRequestPageSize).clamp(
              0,
              pendingRequestPageSize,
            );
            return List.filled(remaining, row);
          }),
        ],
        child: const ClearanceApp(),
      ),
    );
    await tester.pumpAndSettle();
    Finder badge() => find.descendant(
      of: find.byType(NavigationBar),
      matching: find.byType(Badge),
    );
    expect(
      find.descendant(of: badge(), matching: find.text('28')),
      findsOneWidget,
    );
    expect(loads, 2);
    total = 1;
    // Exercise the same refresh callback invoked by a downward swipe.
    final refresh = tester.widget<RefreshIndicator>(
      find.byType(RefreshIndicator),
    );
    final future = refresh.onRefresh();
    await tester.pumpAndSettle();
    await future;
    expect(
      find.descendant(of: badge(), matching: find.text('1')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  test(
    'Registrar badges count all pages and follow queue invalidations',
    () async {
      var verifyTotal = 27;
      var confirmTotal = 26;
      final container = ProviderContainer(
        overrides: [
          registrarQueueProvider.overrideWith(
            (ref, page) async => List.filled(
              (verifyTotal - page * registrarPageSize).clamp(
                0,
                registrarPageSize,
              ),
              RegistrarRequest({}),
            ),
          ),
          registrarFinalQueueProvider.overrideWith(
            (ref, page) async => List.filled(
              (confirmTotal - page * registrarPageSize).clamp(
                0,
                registrarPageSize,
              ),
              FinalConfirmationRequest({}),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(verifyCountProvider, (_, _) {});
      container.listen(confirmCountProvider, (_, _) {});
      expect(await container.read(verifyCountProvider.future), 27);
      expect(await container.read(confirmCountProvider.future), 26);
      verifyTotal = 0;
      confirmTotal = 1;
      container.invalidate(registrarQueueProvider);
      container.invalidate(registrarFinalQueueProvider);
      expect(await container.read(verifyCountProvider.future), 0);
      expect(await container.read(confirmCountProvider.future), 1);
    },
  );

  test('Every tab is guarded by its role and first-login password gate', () {
    final paths = {
      StaffRole.admin: [
        '/admin',
        '/admin/requests',
        '/admin/analytics',
        '/admin/reassign',
        '/admin/reassign/positions',
        '/admin/reassign/document_types',
        '/admin/reassign/clearance_purposes',
        '/admin/reassign/consent',
      ],
      StaffRole.registrar: [
        '/registrar',
        '/registrar/final',
        '/registrar/requests',
        '/registrar/analytics',
      ],
      StaffRole.staff: ['/staff', '/staff/history'],
    };
    for (final role in StaffRole.values) {
      final ready = AccessState(
        AccessStatus.ready,
        profile: testProfile(role: role),
      );
      final firstLogin = AccessState(
        AccessStatus.ready,
        profile: testProfile(role: role, mustChange: true),
      );
      for (final entry in paths.entries) {
        for (final path in entry.value) {
          expect(
            accessRedirect(ready, path),
            entry.key == role ? null : role.homePath,
          );
          expect(accessRedirect(firstLogin, path), '/auth/change-password');
        }
      }
    }
  });
}
