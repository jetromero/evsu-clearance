import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/staff_profile.dart';
import '../widgets/responsive_layout.dart';
import 'queue_counts.dart';

/// The route shell owns desktop navigation, including pushed private pages.
class DesktopShell extends ConsumerWidget {
  const DesktopShell({super.key, required this.child, required this.path});
  final Widget child;
  final String path;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(authControllerProvider);
    if (sizeClass(context) != AppSizeClass.expanded ||
        access.status != AccessStatus.ready ||
        !(path.startsWith('/admin') ||
            path.startsWith('/registrar') ||
            path.startsWith('/staff') ||
            path == '/notifications' ||
            path == '/profile')) {
      return child;
    }
    final role = access.profile!.role;
    final paths = switch (role) {
      StaffRole.admin => [
        '/admin',
        '/admin/requests',
        '/admin/analytics',
        '/admin/setup',
      ],
      StaffRole.registrar => [
        '/registrar',
        '/registrar/final',
        '/registrar/requests',
        '/registrar/analytics',
      ],
      StaffRole.staff => ['/staff', '/staff/history'],
    };
    final labels = switch (role) {
      StaffRole.admin => ['Staff', 'Requests', 'Analytics', 'Setup'],
      StaffRole.registrar => ['Verify', 'Confirm', 'Requests', 'Analytics'],
      StaffRole.staff => ['Pending', 'History'],
    };
    final icons = switch (role) {
      StaffRole.admin => [
        Icons.people_outline,
        Icons.list_alt_outlined,
        Icons.bar_chart_outlined,
        Icons.settings_outlined,
      ],
      StaffRole.registrar => [
        Icons.fact_check_outlined,
        Icons.task_alt,
        Icons.list_alt_outlined,
        Icons.bar_chart_outlined,
      ],
      StaffRole.staff => [Icons.inbox_outlined, Icons.history],
    };
    int count(AsyncValue<int> value) =>
        value.isLoading || value.hasError ? 0 : value.asData?.value ?? 0;
    final counts = switch (role) {
      StaffRole.admin => [0, 0, 0, 0],
      StaffRole.registrar => [
        count(ref.watch(verifyCountProvider)),
        count(ref.watch(confirmCountProvider)),
        0,
        0,
      ],
      StaffRole.staff => [count(ref.watch(pendingCountProvider)), 0],
    };
    final selectionPath =
        path.contains('/request-detail') || path.contains('/verify-qr')
        ? '${role.homePath}/requests'
        : path;
    final selected = paths.lastIndexWhere(
      (p) => selectionPath == p || selectionPath.startsWith('$p/'),
    );
    return Row(
      children: [
        SideNavRail(
          items: [
            for (var i = 0; i < labels.length; i++)
              NavigationDestination(icon: Icon(icons[i]), label: labels[i]),
          ],
          counts: counts,
          selected: selected,
          onSelected: (i) => GoRouter.of(context).go(paths[i]),
        ),
        Expanded(child: child),
      ],
    );
  }
}
