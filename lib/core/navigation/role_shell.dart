import '../widgets/responsive_layout.dart';
import '../theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../auth/domain/staff_profile.dart';
import '../../staff/data/staff_history_repository.dart';
import 'queue_counts.dart';
import '../../profile/presentation/profile_photo_prompt.dart';

/// Each branch has its own Navigator. Switching tabs preserves forms, filters,
/// pagination, and scroll position; pushed detail pages use the root Navigator.
class RoleShell extends ConsumerStatefulWidget {
  const RoleShell({
    super.key,
    required this.role,
    required this.navigationShell,
  });

  final StaffRole role;
  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<RoleShell> createState() => _RoleShellState();
}

class _RoleShellState extends ConsumerState<RoleShell> {
  AsyncValue<int> _verify = const AsyncLoading();
  AsyncValue<int> _confirm = const AsyncLoading();
  AsyncValue<int> _pending = const AsyncLoading();

  @override
  void initState() {
    super.initState();
    // Keep badge subscriptions active while a detail route covers the shell.
    // Otherwise Riverpod pauses them with the route's TickerMode and can refresh
    // their dependencies during the Navigator's return transition.
    if (widget.role == StaffRole.registrar) {
      ref.listenManual(verifyCountProvider, (_, next) {
        setState(() => _verify = next);
      }, fireImmediately: true);
      ref.listenManual(confirmCountProvider, (_, next) {
        setState(() => _confirm = next);
      }, fireImmediately: true);
    } else if (widget.role == StaffRole.staff) {
      ref.listenManual(doneTodayProvider, (_, _) {});
      ref.listenManual(pendingCountProvider, (_, next) {
        setState(() => _pending = next);
      }, fireImmediately: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tabs = switch (widget.role) {
      StaffRole.admin => [
        _tab('Staff', Icons.people_outline),
        _tab('Requests', Icons.list_alt_outlined),
        _tab('Analytics', Icons.bar_chart_outlined),
        _tab('Setup', Icons.settings_outlined),
      ],
      StaffRole.registrar => [
        _tab('Verify', Icons.fact_check_outlined, count: _verify),
        _tab('Confirm', Icons.task_alt, count: _confirm),
        _tab('Requests', Icons.list_alt_outlined),
        _tab('Analytics', Icons.bar_chart_outlined),
      ],
      StaffRole.staff => [
        _tab('Pending', Icons.inbox_outlined, count: _pending),
        _tab('History', Icons.history),
      ],
    };

    return ProfilePhotoPromptHost(
      child: Scaffold(
        body: sizeClass(context) == AppSizeClass.expanded
            ? Row(
                children: [
                  SideNavRail(
                    items: tabs,
                    selected: widget.navigationShell.currentIndex,
                    onSelected: widget.navigationShell.goBranch,
                  ),
                  Expanded(child: widget.navigationShell),
                ],
              )
            : widget.navigationShell,
        bottomNavigationBar: sizeClass(context) == AppSizeClass.expanded
            ? null
            : DecoratedBox(
                decoration: AppTheme.fixedActionBarDecoration,
                child: NavigationBar(
                  selectedIndex: widget.navigationShell.currentIndex,
                  // Reselecting a tab also preserves its current state.
                  onDestinationSelected: widget.navigationShell.goBranch,
                  destinations: tabs,
                ),
              ),
      ),
    );
  }

  NavigationDestination _tab(
    String label,
    IconData icon, {
    AsyncValue<int>? count,
  }) {
    // Loading and errors never display a stale or misleading zero count.
    final total = count != null && !count.isLoading && !count.hasError
        ? count.asData?.value
        : null;
    return NavigationDestination(
      label: label,
      icon: total == null
          ? Icon(icon)
          : Badge.count(
              count: total,
              isLabelVisible: total > 0,
              child: Icon(icon),
            ),
    );
  }
}
