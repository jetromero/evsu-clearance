import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../auth/application/auth_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/loading_skeleton.dart';
import '../../core/widgets/offline_banner.dart';
import '../../core/widgets/secondary_button.dart';
import '../../core/widgets/section_header.dart';
import '../data/staff_repository.dart';

class StaffHomeScreen extends ConsumerStatefulWidget {
  const StaffHomeScreen({super.key});
  @override
  ConsumerState<StaffHomeScreen> createState() => _StaffHomeScreenState();
}

class _StaffHomeScreenState extends ConsumerState<StaffHomeScreen> {
  int _page = 0;
  bool _opening = false;

  Future<void> _refresh() async {
    ref.invalidate(pendingRequestsProvider);
    try {
      await ref.read(pendingRequestsProvider(_page).future);
    } catch (_) {
      /* The list shows an inline error and Retry action. */
    }
  }

  Future<void> _open(StaffRequest request) async {
    if (_opening) return;
    _opening = true;
    final changed = await context.push<bool>('/staff/request/${request.id}');
    _opening = false;
    if (!mounted) return;
    if (changed == true) setState(() => _page = 0);
    // Refresh on return even if another signatory handled the request.
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final queue = ref.watch(pendingRequestsProvider(_page));
    final position = ref.watch(authControllerProvider).profile?.positionName;
    return AccountScaffold(
      title: 'Staff home',
      child: Column(
        children: [
          const OfflineBanner(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: AppTheme.screenPadding,
                children: [
                  SectionHeader(
                    title: 'Pending requests',
                    subtitle: position ?? 'Your signatory queue',
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Requests appear here after Registrar verification and approval by every earlier signatory.',
                    style: AppTheme.requestProgram,
                  ),
                  const SizedBox(height: 24),
                  queue.when(
                    skipLoadingOnRefresh: false,
                    loading: () => const LoadingSkeleton(
                      label: 'Loading pending requests',
                    ),
                    error: (error, _) => Column(
                      children: [
                        InlineMessage(userMessage(error), isError: true),
                        SecondaryButton(label: 'Retry', onPressed: _refresh),
                      ],
                    ),
                    data: (requests) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (requests.isEmpty)
                          const EmptyState(
                            title: 'No pending requests',
                            message:
                                'You’re all caught up. Pull down to check for requests ready for your position.',
                            icon: Icons.task_alt,
                          ),
                        for (final request in requests) ...[
                          ListTile(
                            title: Text(
                              request.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${request.studentId} · ${request.program}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _open(request),
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (_page > 0 ||
                            requests.length == pendingRequestPageSize)
                          Row(
                            children: [
                              Expanded(
                                child: TextButton(
                                  onPressed: _page == 0
                                      ? null
                                      : () => setState(() => _page--),
                                  child: const Text('Previous'),
                                ),
                              ),
                              Text('Page ${_page + 1}'),
                              Expanded(
                                child: TextButton(
                                  onPressed:
                                      requests.length < pendingRequestPageSize
                                      ? null
                                      : () => setState(() => _page++),
                                  child: const Text('Next'),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
