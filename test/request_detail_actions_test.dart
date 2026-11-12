import 'dart:async';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:evsu_clearance/core/theme/app_theme.dart';
import 'package:evsu_clearance/core/widgets/design_widgets.dart';
import 'package:evsu_clearance/registrar/data/registrar_repository.dart';
import 'package:evsu_clearance/requests/data/request_detail_repository.dart';
import 'package:evsu_clearance/requests/data/request_list_repository.dart';
import 'package:evsu_clearance/requests/presentation/request_detail_screen.dart';
import 'package:evsu_clearance/requests/presentation/request_list_data.dart';
import 'package:evsu_clearance/student/presentation/request_timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'support/fake_repositories.dart';

Map<String, dynamic> detail(String status) => {
  'id': 'request-1',
  'reference_code': 'EVSU-ABC23456',
  'student_name': 'Test Student',
  'student_id': '2026-001',
  'programs': {'name': 'Test Program'},
  'academic_terms': {'name': 'Test Term'},
  'birthdate': '2000-01-02',
  'email': 'student@example.invalid',
  'student_type_code': 'alumni',
  'submitted_at': '2026-10-28',
  'status': status,
  'registrar_verified_at': status == 'submitted' ? null : '2026-10-28',
  'rejection_stage': 'signatory',
  'rejection_remarks': 'Return the library book.',
  'rejecting_office': 'Library',
  'rejected_at': '2026-11-10',
  'clearance_approvals': [
    {
      'step_order': 1,
      'position_name': 'Library',
      'status': status == 'rejected' ? 'rejected' : 'pending',
      'acted_at': status == 'rejected' ? '2026-11-10' : null,
    },
  ],
};

Future<void> openDetail(
  WidgetTester tester,
  StaffRole role,
  Future<Map<String, dynamic>?> Function() load, {
  double scale = 1,
}) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final auth = FakeAuthRepository(
    profile: testProfile(role: role),
    signedIn: true,
  );
  addTearDown(auth.events.close);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => RequestDetailScreen(
          target: RequestDetailTarget(
            RequestListRow(detail('submitted')),
            RequestListKind.all,
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        requestDetailProvider.overrideWith((ref, id) => load()),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final role in [StaffRole.registrar, StaffRole.admin]) {
    for (final status in [
      'submitted',
      'in_progress',
      'awaiting_final_confirmation',
      'rejected',
      'completed',
    ]) {
      testWidgets(
        '${role.name} actions use live $status status from any list',
        (tester) async {
          await openDetail(tester, role, () async => detail(status));
          final canAct =
              role == StaffRole.registrar &&
              ['submitted', 'awaiting_final_confirmation'].contains(status);
          expect(
            find.byType(BottomActionBar),
            canAct ? findsOneWidget : findsNothing,
          );
          expect(
            find.widgetWithText(OutlinedButton, 'Reject'),
            canAct ? findsOneWidget : findsNothing,
          );
          expect(
            find.widgetWithText(FilledButton, 'Verify'),
            canAct && status == 'submitted' ? findsOneWidget : findsNothing,
          );
          expect(
            find.widgetWithText(FilledButton, 'Confirm'),
            canAct && status == 'awaiting_final_confirmation'
                ? findsOneWidget
                : findsNothing,
          );
          expect(find.text('Review rejection'), findsNothing);
          expect(find.byType(StatusTimeline), findsOneWidget);
          expect(find.text('Birthdate'), findsOneWidget);
          expect(find.text('Jan 2, 2000'), findsOneWidget);
          if (status == 'rejected') {
            await tester.ensureVisible(find.text('Rejected by Library'));
            expect(find.text('Return the library book.'), findsOneWidget);
            expect(find.text('Nov 10, 2026'), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('No actions while current status is loading or fails to load', (
    tester,
  ) async {
    final pending = Completer<Map<String, dynamic>?>();
    await openDetail(tester, StaffRole.registrar, () => pending.future);
    expect(find.byType(BottomActionBar), findsNothing);
    pending.completeError(Exception('Offline'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomActionBar), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Read-only details fit a small phone at 1.3 text scale', (
    tester,
  ) async {
    await openDetail(
      tester,
      StaffRole.registrar,
      () async => detail('rejected'),
      scale: 1.3,
    );
    await tester.ensureVisible(find.text('Registrar final confirmation'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'An old in-progress rejection URL cannot load an actionable form',
    (tester) async {
      await openDetail(
        tester,
        StaffRole.registrar,
        () async => detail('in_progress'),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(RequestDetailScreen)),
      );
      expect(
        await container.read(
          registrarRequestProvider((
            id: 'request-1',
            status: 'in_progress',
            step: 1,
          )).future,
        ),
        isNull,
      );
    },
  );
}
