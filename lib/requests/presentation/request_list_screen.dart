import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../analytics/data/analytics_repository.dart';
import '../../auth/application/auth_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_select_field.dart';
import '../../core/widgets/csv_export_button.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/loading_skeleton.dart';
import '../../core/widgets/offline_banner.dart';
import '../../core/widgets/secondary_button.dart';
import '../../core/widgets/section_header.dart';
import '../../core/widgets/status_badge.dart';
import '../data/request_list_repository.dart';

class RequestListScreen extends ConsumerStatefulWidget {
  const RequestListScreen({super.key});
  @override
  ConsumerState<RequestListScreen> createState() => _RequestListScreenState();
}

class _RequestListScreenState extends ConsumerState<RequestListScreen> {
  String? _termId;
  int _page = 0;

  Future<String> _exportRequests(String termId, String termName) async {
    final identity = requestListIdentity(ref.read(authControllerProvider));
    final repository = ref.read(requestListRepositoryProvider);
    final all = <RequestListRow>[];
    // Fetch fresh pages directly so an off-screen page provider cannot dispose
    // while a slow export is still loading. RLS also checks every query.
    for (var page = 0; ; page++) {
      final next = await repository.page(termId, page);
      if (!mounted ||
          requestListIdentity(ref.read(authControllerProvider)) != identity) {
        throw const AppException('Sign in again to export.');
      }
      all.addAll(next);
      if (next.length < requestListPageSize) break;
    }
    return requestsCsv(termName, all);
  }

  Future<void> _refresh() async {
    ref.invalidate(requestListProvider);
    ref.invalidate(analyticsTermsProvider);
    try {
      await ref.read(analyticsTermsProvider.future);
    } catch (_) {
      // The list shows an inline error with a Retry action.
    }
  }

  Widget _error(Object error) => Column(
    children: [
      InlineMessage(userMessage(error), isError: true),
      SecondaryButton(label: 'Retry', onPressed: _refresh),
    ],
  );

  @override
  Widget build(BuildContext context) => AccountScaffold(
    title: 'Request lists',
    alwaysShowBack: true,
    backFallback:
        ref.watch(authControllerProvider).profile?.role.homePath ?? '/',
    child: Column(
      children: [
        const OfflineBanner(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              padding: AppTheme.screenPadding,
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                const SectionHeader(
                  title: 'Clearance requests',
                  subtitle:
                      'All statuses for the selected term. CSV includes every page.',
                ),
                const SizedBox(height: 24),
                ref
                    .watch(analyticsTermsProvider)
                    .when(
                      skipLoadingOnRefresh: false,
                      loading: () => const LoadingSkeleton(
                        label: 'Loading academic terms',
                      ),
                      error: (e, _) => _error(e),
                      data: (terms) {
                        if (terms.isEmpty) {
                          return const EmptyState(
                            title: 'No academic terms yet',
                          );
                        }
                        final term = terms.firstWhere(
                          (t) => t['academic_term_id'] == _termId,
                          orElse: () => terms.first,
                        );
                        final id = term['academic_term_id'] as String;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AppSelectField<String>(
                              label: 'Academic term',
                              initialValue: id,
                              options: [
                                for (final t in terms)
                                  AppSelectOption(
                                    value: t['academic_term_id'] as String,
                                    label: t['term_name'] as String,
                                  ),
                              ],
                              onChanged: (value) => setState(() {
                                _termId = value;
                                _page = 0;
                              }),
                            ),
                            const SizedBox(height: 12),
                            ref
                                .watch(
                                  requestListProvider((
                                    termId: id,
                                    page: _page,
                                  )),
                                )
                                .when(
                                  skipLoadingOnRefresh: false,
                                  loading: () => const LoadingSkeleton(
                                    label: 'Loading requests',
                                  ),
                                  error: (e, _) => _error(e),
                                  data: (rows) => Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      CsvExportButton(
                                        key: ValueKey(id),
                                        filename: 'clearance-requests-$id.csv',
                                        load: () => _exportRequests(
                                          id,
                                          term['term_name'] as String,
                                        ),
                                      ),
                                      const SizedBox(height: 24),
                                      if (rows.isEmpty)
                                        const EmptyState(
                                          title: 'No requests on this page',
                                        ),
                                      for (final row in rows) ...[
                                        AppCard(
                                          title: row.name,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                row.reference,
                                                style: AppTheme.referenceCode,
                                              ),
                                              Text(
                                                row.program,
                                                style: AppTheme.requestProgram,
                                              ),
                                              const SizedBox(height: 8),
                                              StatusBadge(
                                                status: switch (row
                                                    .data['status']) {
                                                  'completed' =>
                                                    ClearanceStatus.approved,
                                                  'rejected' =>
                                                    ClearanceStatus.rejected,
                                                  _ => ClearanceStatus.pending,
                                                },
                                                label: row.status,
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                      ],
                                      Row(
                                        children: [
                                          Expanded(
                                            child: TextButton(
                                              onPressed: _page == 0
                                                  ? null
                                                  : () =>
                                                        setState(() => _page--),
                                              child: const Text('Previous'),
                                            ),
                                          ),
                                          Text('Page ${_page + 1}'),
                                          Expanded(
                                            child: TextButton(
                                              onPressed:
                                                  rows.length <
                                                      requestListPageSize
                                                  ? null
                                                  : () =>
                                                        setState(() => _page++),
                                              child: const Text('Next'),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                          ],
                        );
                      },
                    ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
