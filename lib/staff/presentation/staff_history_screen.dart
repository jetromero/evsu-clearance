import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/design_widgets.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/compact_list_row.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/list_filter_chips.dart';
import '../../core/widgets/loading_skeleton.dart';
import '../../core/widgets/reference_code_row.dart';
import '../../core/widgets/secondary_button.dart';
import '../../core/widgets/section_header.dart';
import '../../core/widgets/status_badge.dart';
import '../../student/domain/student_clearance.dart';
import '../data/staff_history_repository.dart';

class StaffHistoryScreen extends ConsumerStatefulWidget {
  const StaffHistoryScreen({super.key});

  @override
  ConsumerState<StaffHistoryScreen> createState() => _StaffHistoryScreenState();
}

class _StaffHistoryScreenState extends ConsumerState<StaffHistoryScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  int _page = 0;
  String _query = '';
  String? _action;
  HistoryQuery get _target => (page: _page, search: _query, action: _action);

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(staffHistoryProvider);
    try {
      await ref.read(staffHistoryProvider(_target).future);
    } catch (_) {
      /* The list shows the error and Retry action. */
    }
  }

  String _date(StaffHistoryEntry entry) => displayDate(
    dateOnly(DateTime.parse(entry.date).toUtc().add(const Duration(hours: 8))),
  );

  void _showEntry(StaffHistoryEntry entry) {
    showAppBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: AppTheme.screenPadding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(title: entry.name, subtitle: entry.program),
              const SizedBox(height: 12),
              ReferenceCodeRow(code: entry.reference),
              Text(
                '${entry.data['position_name'] ?? 'Signatory'}',
                style: AppTheme.requestProgram,
              ),
              Text('${entry.data['term']}', style: AppTheme.requestTerm),
              const SizedBox(height: 12),
              Text(
                '${entry.action == 'approved' ? 'Approved' : 'Rejected'} \u00b7 ${_date(entry)}',
                style: AppTheme.timelineTitle,
              ),
              if (entry.remarks?.isNotEmpty ?? false) ...[
                const SizedBox(height: 12),
                Text(entry.remarks!),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AccountScaffold(
    title: 'History',
    isRoleTab: true,
    child: RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: AppTheme.screenPadding,
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SectionHeader(
            title: 'Your decisions',
            subtitle: 'Approvals and rejections, newest first.',
          ),
          const SizedBox(height: 24),
          SearchField(
            controller: _search,
            maxLength: 200,
            onChanged: (value) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 300), () {
                if (mounted) {
                  setState(() {
                    _query = value.trim();
                    _page = 0;
                  });
                }
              });
            },
          ),
          const SizedBox(height: 12),
          ListFilterChips<String?>(
            options: const {
              null: 'All',
              'approved': 'Approved',
              'rejected': 'Rejected',
            },
            value: _action,
            onChanged: (value) => setState(() {
              _action = value;
              _page = 0;
            }),
          ),
          const SizedBox(height: 12),
          ref
              .watch(staffHistoryProvider(_target))
              .when(
                skipLoadingOnRefresh: false,
                loading: () =>
                    const LoadingSkeleton(label: 'Loading your decisions'),
                error: (error, _) => Column(
                  children: [
                    InlineMessage(userMessage(error), isError: true),
                    SecondaryButton(label: 'Retry', onPressed: _refresh),
                  ],
                ),
                data: (page) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (page.entries.isEmpty &&
                        sizeClass(context) != AppSizeClass.expanded)
                      EmptyState(
                        title: _query.isEmpty && _action == null
                            ? 'No decisions yet'
                            : 'No matching decisions',
                        message:
                            'Your saved approvals and rejections appear here.',
                        icon: Icons.history,
                      ),
                    if (sizeClass(context) == AppSizeClass.expanded)
                      AppDataTable(
                        headers: const ['Student', 'Program', 'Action', 'Date'],
                        emptyMessage: _query.isEmpty && _action == null
                            ? 'No decisions yet'
                            : 'No matching decisions',
                        rows: [
                          for (final e in page.entries)
                            [e.name, e.program, e.action, _date(e)],
                        ],
                        onTap: (i) => _showEntry(page.entries[i]),
                      )
                    else
                      for (final entry in page.entries) ...[
                        CompactListRow(
                          name: entry.name,
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.program,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(_date(entry)),
                            ],
                          ),
                          trailing: StatusBadge(
                            status: entry.action == 'approved'
                                ? ClearanceStatus.approved
                                : ClearanceStatus.rejected,
                          ),
                          onTap: () => _showEntry(entry),
                        ),
                        const SizedBox(height: 8),
                      ],
                    if (_page > 0 || page.totalCount > staffHistoryPageSize)
                      Row(
                        children: [
                          Expanded(
                            child: AppTextButton(
                              onPressed: _page == 0
                                  ? null
                                  : () => setState(() => _page--),
                              child: const Text('Previous'),
                            ),
                          ),
                          Text('Page ${_page + 1}'),
                          Expanded(
                            child: AppTextButton(
                              onPressed:
                                  (_page + 1) * staffHistoryPageSize >=
                                      page.totalCount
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
  );
}
