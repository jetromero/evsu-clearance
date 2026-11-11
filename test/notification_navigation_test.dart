import 'dart:async';
import 'dart:convert';
import 'package:evsu_clearance/app.dart';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:evsu_clearance/core/notifications/inbox.dart';
import 'package:evsu_clearance/core/notifications/notifications_screen.dart';
import 'package:evsu_clearance/core/notifications/notification_navigation.dart';
import 'package:evsu_clearance/core/notifications/notification_service.dart';
import 'package:evsu_clearance/analytics/data/analytics_repository.dart';
import 'package:evsu_clearance/registrar/data/registrar_repository.dart';
import 'package:evsu_clearance/staff/data/staff_repository.dart';
import 'package:evsu_clearance/staff/presentation/staff_request_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'support/fake_repositories.dart';
import 'support/fake_staff_repository.dart';

void main() {
  for (final ingress in ['inbox', 'push', 'cold push']) {
    for (final event in [
      (StaffRole.staff, 'overdue_reminder', '/staff', 0),
      (StaffRole.staff, 'step_reached', '/staff/request/request-1', -1),
      (StaffRole.registrar, 'new_request', '/registrar', 0),
      (StaffRole.registrar, 'ready_for_confirmation', '/registrar/final', 1),
      (StaffRole.registrar, 'request_resubmitted', '/registrar/requests', 2),
      (StaffRole.admin, 'new_request', '/admin/requests', 1),
    ]) {
      testWidgets(
        '$ingress: ${event.$1.name} ${event.$2} navigates without duplicate navigators',
        (tester) async {
          final auth = FakeAuthRepository(
            profile: testProfile(role: event.$1),
            signedIn: true,
          );
          final pushes = StreamController<String>.broadcast();
          final updates = StreamController<List<InboxItem>>.broadcast();
          addTearDown(auth.events.close);
          addTearDown(pushes.close);
          addTearDown(updates.close);
          addTearDown(() => tester.pumpWidget(const SizedBox()));
          final notice = InboxItem({
            'id': 'notice',
            'type': event.$2,
            'title': 'Test notification',
            'body': 'Review pending work.',
            'request_id': event.$2 == 'step_reached' ? 'request-1' : null,
            'created_at': DateTime.now().toIso8601String(),
            'read_at': null,
          });
          final payload = jsonEncode({
            'in_app_notification_id': notice.id,
            'kind': 'request_status',
          });
          if (ingress == 'cold push') {
            NotificationService.instance.initialKind = payload;
          }
          addTearDown(() => NotificationService.instance.initialKind = null);
          final markedOnRoutes = <String>[];
          GoRouter? routerDuringMark;
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                authRepositoryProvider.overrideWithValue(auth),
                analyticsTermsProvider.overrideWith((ref) async => []),
                registrarQueueProvider(0).overrideWith((ref) async => []),
                registrarFinalQueueProvider(0).overrideWith((ref) async => []),
                pendingRequestsProvider(0).overrideWith((ref) async => []),
                staffRepositoryProvider.overrideWithValue(
                  FakeStaffRepository(),
                ),
                notificationOpensProvider.overrideWithValue(pushes.stream),
                inboxProvider.overrideWith((ref) => updates.stream),
                inboxLookupProvider.overrideWith(
                  (ref) =>
                      (id) async => id == notice.id ? notice : null,
                ),
                inboxReadActionProvider.overrideWith(
                  (ref) => (id) async {
                    final router = GoRouter.of(
                      tester.element(find.byType(Scaffold).first),
                    );
                    routerDuringMark = router;
                    markedOnRoutes.add(router.state.uri.path);
                    // Model the database read marker arriving during the transition.
                    updates.add([
                      InboxItem({
                        ...notice.data,
                        'read_at': DateTime.now().toIso8601String(),
                      }),
                    ]);
                  },
                ),
              ],
              child: const ClearanceApp(),
            ),
          );
          await tester.pumpAndSettle();
          final router = GoRouter.of(
            tester.element(find.byType(Scaffold).first),
          );
          updates.add([notice]);
          await tester.pumpAndSettle();
          if (ingress == 'inbox') {
            await tester.tap(find.byIcon(Icons.notifications_outlined));
            await tester.pumpAndSettle();
            expect(find.byType(NotificationsScreen), findsOneWidget);
            await tester.tap(find.text('Test notification'));
          } else if (ingress == 'push') {
            // Same state as opening a push while the inbox is already on root.
            await tester.tap(find.byIcon(Icons.notifications_outlined));
            await tester.pumpAndSettle();
            pushes.add(payload);
          }
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(router.state.uri.path, event.$3);
          expect(identical(routerDuringMark, router), isTrue);
          expect(markedOnRoutes, [event.$3]);
          if (event.$4 == -1) {
            expect(find.byType(StaffRequestScreen), findsOneWidget);
            // Root details keep the inbox for both app-bar and Android Back.
            if (ingress == 'inbox') {
              await tester.tap(find.byTooltip('Back'));
            } else {
              await tester.binding.handlePopRoute();
            }
            await tester.pumpAndSettle();
            expect(
              find.byType(NotificationsScreen),
              ingress == 'cold push' ? findsNothing : findsOneWidget,
            );
            if (ingress != 'cold push') {
              await tester.binding.handlePopRoute();
              await tester.pumpAndSettle();
            }
          } else {
            expect(find.byType(NotificationsScreen), findsNothing);
            expect(
              tester
                  .widget<NavigationBar>(find.byType(NavigationBar))
                  .selectedIndex,
              event.$4,
            );
            expect(
              router.canPop(),
              isFalse,
            ); // Tab switches never stack another shell.
            // Reopen and close the inbox after the switch; Back restores that tab.
            await tester.tap(find.byIcon(Icons.notifications_outlined));
            await tester.pumpAndSettle();
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            expect(
              tester
                  .widget<NavigationBar>(find.byType(NavigationBar))
                  .selectedIndex,
              event.$4,
            );
          }
          expect(tester.takeException(), isNull);
          expect(
            identical(
              router,
              GoRouter.of(tester.element(find.byType(Scaffold).first)),
            ),
            isTrue,
          );
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }
}
