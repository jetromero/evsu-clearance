import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'notification_service.dart';
import '../../auth/domain/staff_profile.dart';
import 'inbox.dart';

final notificationOpensProvider = Provider<Stream<String>>(
  (ref) => NotificationService.instance.opens,
);

/// A tab is part of the existing StatefulShellRoute, not another root page.
/// Pushing it above the inbox would mount the same branch Navigator keys twice.
/// Detail pages are independent root pages and preserve the inbox on Back.
void openInboxDestination(GoRouter router, StaffRole role, InboxItem item) {
  final destination = inboxDestination(role, item);
  if (role == StaffRole.staff &&
      item.type == 'step_reached' &&
      item.requestId != null) {
    router.push(destination);
  } else {
    router.go(destination);
  }
}
