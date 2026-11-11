import 'dart:async';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:evsu_clearance/core/notifications/inbox.dart';
import 'package:evsu_clearance/core/notifications/notifications_screen.dart';
import 'package:evsu_clearance/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

InboxItem item(
  String type, {
  String? request = 'request-1',
  bool read = false,
}) => InboxItem({
  'id': 'notice-1',
  'type': type,
  'title': 'Ready to review',
  'body': 'Open your pending requests.',
  'request_id': request,
  'created_at': DateTime.now().toIso8601String(),
  'read_at': read ? 'read' : null,
});
void main() {
  test('Inbox and push destinations follow role and event', () {
    expect(
      inboxDestination(StaffRole.staff, item('step_reached')),
      '/staff/request/request-1',
    );
    expect(
      inboxDestination(
        StaffRole.staff,
        item('overdue_reminder', request: null),
      ),
      '/staff',
    );
    expect(
      inboxDestination(StaffRole.registrar, item('new_request')),
      '/registrar',
    );
    expect(
      inboxDestination(StaffRole.registrar, item('ready_for_confirmation')),
      '/registrar/final',
    );
    expect(
      inboxDestination(StaffRole.registrar, item('request_resubmitted')),
      '/registrar/requests',
    );
    expect(
      inboxDestination(StaffRole.admin, item('new_request')),
      '/admin/requests',
    );
  });
  testWidgets('Bell reflects live unread updates and opens the inbox', (
    tester,
  ) async {
    final updates = StreamController<List<InboxItem>>();
    addTearDown(updates.close);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: InboxBell()),
        ),
        GoRoute(
          path: '/notifications',
          builder: (_, _) => const Scaffold(body: Text('Inbox opened')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [inboxProvider.overrideWith((ref) => updates.stream)],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    updates.add([item('step_reached')]);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Notifications, 1 unread'), findsOneWidget);
    updates.add([item('step_reached', read: true)]);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Notifications'), findsOneWidget);
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('Inbox opened'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
