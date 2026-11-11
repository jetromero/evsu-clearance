import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../auth/application/auth_controller.dart';
import '../theme/app_theme.dart';
import '../utils/app_error.dart';
import '../widgets/account_scaffold.dart';
import '../widgets/empty_state.dart';
import '../widgets/inline_message.dart';
import '../widgets/loading_skeleton.dart';
import '../widgets/secondary_button.dart';
import 'inbox.dart';

class InboxBell extends ConsumerWidget {
  const InboxBell({super.key, this.enabled = true});
  final bool enabled;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(unreadInboxProvider);
    return IconButton(
      tooltip: count == 0 ? 'Notifications' : 'Notifications, $count unread',
      onPressed: enabled ? () => context.push('/notifications') : null,
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text(count > 99 ? '99+' : '$count'),
        child: const Icon(Icons.notifications_outlined),
      ),
    );
  }
}

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});
  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  bool _busy = false;
  String? _error;
  Future<void> _refresh() async {
    ref.invalidate(inboxProvider);
    try {
      await ref.read(inboxProvider.future);
    } catch (_) {
      /* Inline error below. */
    }
  }

  Future<void> _read([InboxItem? item]) async {
    if (_busy) return;
    final owner = ref.read(inboxOwnerProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await markInboxRead(ref, id: item?.id);
      if (!mounted || owner != ref.read(inboxOwnerProvider)) return;
      if (item != null) {
        final role = ref.read(authControllerProvider).profile!.role;
        context.push(inboxDestination(role, item));
      }
    } catch (error) {
      if (mounted) setState(() => _error = userMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(inboxProvider);
    return AccountScaffold(
      title: 'Notifications',
      alwaysShowBack: true,
      backFallback:
          ref.watch(authControllerProvider).profile?.role.homePath ?? '/',
      actions: [
        TextButton(
          onPressed: _busy || ref.watch(unreadInboxProvider) == 0
              ? null
              : () => _read(),
          child: Text(_busy ? 'Saving...' : 'Mark all as read'),
        ),
      ],
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: AppTheme.screenPadding,
          children: [
            if (_error != null) InlineMessage(_error!, isError: true),
            ...items.when(
              loading: () => [
                const LoadingSkeleton(label: 'Loading notifications'),
              ],
              error: (error, _) => [
                InlineMessage(userMessage(error), isError: true),
                SecondaryButton(label: 'Retry', onPressed: _refresh),
              ],
              data: (rows) {
                if (rows.isEmpty) {
                  return [
                    const EmptyState(
                      title: 'No notifications yet',
                      message:
                          'Updates about your clearance work will appear here.',
                      icon: Icons.notifications_outlined,
                    ),
                  ];
                }
                final now = DateTime.now();
                final today = DateTime(now.year, now.month, now.day);
                return [
                  for (final group in [true, false]) ...[
                    if (rows.any(
                      (item) => !item.created.isBefore(today) == group,
                    ))
                      Padding(
                        padding: AppTheme.historyEntryPadding,
                        child: Text(
                          group ? 'Today' : 'Earlier',
                          style: AppTheme.listRowTitle,
                        ),
                      ),
                    for (final item in rows.where(
                      (item) => !item.created.isBefore(today) == group,
                    )) ...[
                      NotificationRow(
                        item: item,
                        now: now,
                        onTap: _busy ? null : () => _read(item),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                ];
              },
            ),
          ],
        ),
      ),
    );
  }
}

class NotificationRow extends StatelessWidget {
  const NotificationRow({
    super.key,
    required this.item,
    required this.now,
    required this.onTap,
  });
  final InboxItem item;
  final DateTime now;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final elapsed = now.difference(item.created);
    final time = elapsed.inDays > 0
        ? '${elapsed.inDays}d ago'
        : elapsed.inHours > 0
        ? '${elapsed.inHours}h ago'
        : elapsed.inMinutes > 0
        ? '${elapsed.inMinutes}m ago'
        : 'Just now';
    return ListTile(
      onTap: onTap,
      leading: Icon(switch (item.type) {
        'new_request' => Icons.inbox_outlined,
        'ready_for_confirmation' => Icons.task_alt,
        'request_resubmitted' => Icons.replay,
        'overdue_reminder' => Icons.schedule,
        _ => Icons.assignment_outlined,
      }),
      title: Text(item.title, style: AppTheme.listRowTitle),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.body,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.listRowSubtitle,
          ),
          Text(time, style: AppTheme.listRowSubtitle),
        ],
      ),
      trailing: item.unread ? Badge(label: null) : null,
    );
  }
}
