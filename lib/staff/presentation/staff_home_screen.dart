import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/design_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../auth/application/auth_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/compact_list_row.dart';
import '../../core/widgets/list_filter_chips.dart';
import '../../core/widgets/status_badge.dart';
import '../../core/widgets/summary_strip.dart';
import 'pending_queue.dart';
import '../data/staff_history_repository.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/loading_skeleton.dart';
import '../../core/widgets/secondary_button.dart';
import '../../core/widgets/section_header.dart';
import '../data/staff_repository.dart';
import '../../requests/data/release_authority.dart';

class StaffHomeScreen extends ConsumerStatefulWidget {
  const StaffHomeScreen({super.key});
  @override
  ConsumerState<StaffHomeScreen> createState() => _StaffHomeScreenState();
}

class _StaffHomeScreenState extends ConsumerState<StaffHomeScreen> {
  int _page = 0;
  final _search = TextEditingController();
  PendingFilter _filter = PendingFilter.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _opening = false;

  Future<void> _refresh() async {
    ref.invalidate(releaseAuthorityProvider);
    ref.invalidate(pendingRequestsProvider);
    ref.invalidate(queueNowProvider);
    ref.invalidate(staffHistoryProvider);
    try {
      await ref.read(pendingQueueProvider.future);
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
    final queue = ref.watch(pendingQueueProvider);
    final position = ref.watch(authControllerProvider).profile?.positionName;
    final now = ref.watch(queueNowProvider);
    final overdueLimit = ref.watch(overdueAfterProvider);
    return AccountScaffold(
      title: 'Pending',
      isRoleTab: true,
      actions: [
        if (ref.watch(releaseAuthorityProvider).asData?.value == true)
          IconButton(
            tooltip: 'Verify QR (acting for Registrar)',
            icon: const Icon(Icons.qr_code_scanner),
            onPressed: () => context.push('/staff/verify-qr'),
          ),
      ],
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
              'Oldest submissions first. Overdue after five calendar days at your step.',
              style: AppTheme.requestProgram,
            ),
            const SizedBox(height: 24),
            SearchField(
              controller: _search,
              onChanged: (_) => setState(() => _page = 0),
            ),
            const SizedBox(height: 12),
            ListFilterChips(
              options: {
                PendingFilter.all: 'All',
                if (overdueLimit != null) PendingFilter.overdue: 'Overdue',
                PendingFilter.graduating: 'Graduating',
                PendingFilter.graduated: 'Graduated',
                PendingFilter.shiftee: 'Shiftees',
                PendingFilter.transferee: 'Transferees',
                PendingFilter.returnee: 'Returnees',
              },
              value: _filter,
              onChanged: (value) => setState(() {
                _filter = value;
                _page = 0;
              }),
            ),
            const SizedBox(height: 12),
            queue.when(
              skipLoadingOnRefresh: false,
              loading: () =>
                  const LoadingSkeleton(label: 'Loading pending requests'),
              error: (error, _) => Column(
                children: [
                  InlineMessage(userMessage(error), isError: true),
                  SecondaryButton(label: 'Retry', onPressed: _refresh),
                ],
              ),
              data: (requests) => _requests(requests, now, overdueLimit),
            ),
          ],
        ),
      ),
    );
  }

  Widget _requests(
    List<StaffRequest> requests,
    DateTime now,
    Duration? overdueLimit,
  ) {
    final doneToday = ref.watch(doneTodayProvider);
    final filtered = filterPending(
      requests,
      _search.text,
      _filter,
      now,
      overdueLimit,
    );
    final lastPage = filtered.isEmpty
        ? 0
        : (filtered.length - 1) ~/ pendingRequestPageSize;
    final page = _page.clamp(0, lastPage);
    final visible = filtered
        .skip(page * pendingRequestPageSize)
        .take(pendingRequestPageSize);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SummaryStrip(
          figures: [
            SummaryFigure('Pending', '${requests.length}'),
            SummaryFigure(
              'Overdue',
              overdueLimit == null
                  ? '\u2014'
                  : '${requests.where((request) => isOverdue(request, now, overdueLimit)).length}',
              hint: overdueLimit == null ? 'Not set' : null,
            ),
            SummaryFigure(
              'Done today',
              doneToday.asData?.value.toString() ?? '\u2014',
              hint: doneToday.hasError
                  ? 'Unavailable'
                  : doneToday.isLoading
                  ? 'Loading...'
                  : null,
            ),
          ],
        ),
        if (doneToday.hasError)
          AppTextButton(
            onPressed: () => ref.invalidate(staffHistoryProvider),
            child: const Text('Retry daily total'),
          ),
        const SizedBox(height: 16),
        if (filtered.isEmpty &&
            sizeClass(context) != AppSizeClass.expanded) ...[
          EmptyState(
            title: requests.isEmpty
                ? 'No pending requests'
                : 'No matching requests',
            message: requests.isEmpty
                ? (sizeClass(context) == AppSizeClass.expanded
                      ? 'You are all caught up.'
                      : 'You are all caught up. Pull down to check for new requests.')
                : 'Try a different student, program, or filter.',
            icon: Icons.task_alt,
          ),
          if (requests.isNotEmpty)
            SecondaryButton(
              label: 'Clear search and filters',
              onPressed: () => setState(() {
                _search.clear();
                _filter = PendingFilter.all;
                _page = 0;
              }),
            ),
        ],
        if (sizeClass(context) == AppSizeClass.expanded)
          AppDataTable(
            headers: const ['Name', 'Reference', 'Program', 'Waiting'],
            rows: [
              for (final r in visible)
                [r.name, r.reference, r.program, waitingLabel(r, now)],
            ],
            onTap: (i) {
              if (!_opening) {
                _open(visible.elementAt(i));
              }
            },
          )
        else
          for (final request in visible) ...[
            CompactListRow(
              name: request.name,
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${request.program} \u00b7 ${requestKind(request)?.label ?? 'Student'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    waitingLabel(request, now),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
              trailing: isOverdue(request, now, overdueLimit)
                  ? const StatusBadge(
                      status: ClearanceStatus.rejected,
                      label: 'Overdue',
                      icon: Icons.schedule,
                    )
                  : null,
              onTap: _opening ? null : () => _open(request),
            ),
            const SizedBox(height: 8),
          ],
        if (lastPage > 0)
          Row(
            children: [
              Expanded(
                child: AppTextButton(
                  onPressed: page == 0
                      ? null
                      : () => setState(() => _page = page - 1),
                  child: const Text('Previous'),
                ),
              ),
              Text('Page ${page + 1}'),
              Expanded(
                child: AppTextButton(
                  onPressed: page == lastPage
                      ? null
                      : () => setState(() => _page = page + 1),
                  child: const Text('Next'),
                ),
              ),
            ],
          ),
      ],
    );
  }
}
