import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/design_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../analytics/data/analytics_repository.dart';
import '../../auth/application/auth_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/csv_export_button.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/loading_skeleton.dart';
import '../../core/widgets/secondary_button.dart';
import '../../registrar/data/registrar_repository.dart';
import '../../student/domain/student_clearance.dart';
import '../data/request_list_repository.dart';
import 'request_list_data.dart';
import 'request_list_header.dart';
import 'request_row.dart';
import 'request_detail_screen.dart';
import 'registrar_queue_timing.dart';

class RequestListScreen extends ConsumerStatefulWidget {
  const RequestListScreen({
    super.key,
    this.isRoleTab = false,
    this.kind = RequestListKind.all,
  });
  final bool isRoleTab;
  final RequestListKind kind;
  @override
  ConsumerState<RequestListScreen> createState() => _RequestListScreenState();
}

class _RequestListScreenState extends ConsumerState<RequestListScreen> {
  String? _selectedId;
  bool _showDetail = false;
  final _search = TextEditingController();
  String? _termId;
  String _status = 'all';
  StudentKind? _studentType;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(requestListProvider);
    ref.invalidate(registrarQueueProvider);
    ref.invalidate(registrarFinalQueueProvider);
    ref.invalidate(executiveRequestsProvider);
    ref.invalidate(analyticsTermsProvider);
    ref.invalidate(requestProgramCodesProvider);
    try {
      await ref.read(analyticsTermsProvider.future);
    } catch (_) {
      /* Inline retry below. */
    }
  }

  Widget _error(Object error) => Padding(
    padding: AppTheme.screenPadding,
    child: Column(
      children: [
        InlineMessage(userMessage(error), isError: true),
        SecondaryButton(label: 'Retry', onPressed: _refresh),
      ],
    ),
  );

  Future<void> _open(RequestListRow row, String termName) async {
    if (_showDetail) {
      setState(() => _selectedId = row.data['id'] as String);
      return;
    }
    final home = ref.read(authControllerProvider).profile!.role.homePath;
    await context.push(
      '$home/request-detail?id=${Uri.encodeQueryComponent(row.data['id'] as String)}',
      extra: RequestDetailTarget(
        RequestListRow({
          ...row.data,
          'academic_terms': {'name': termName},
        }),
        widget.kind,
      ),
    );
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final codes =
        ref.watch(requestProgramCodesProvider).asData?.value ??
        <String, String>{};
    return AccountScaffold(
      actions: [
        IconButton(
          tooltip: 'Verify QR',
          icon: const Icon(Icons.qr_code_scanner),
          onPressed: () => context.push(
            '${ref.read(authControllerProvider).profile!.role.homePath}/verify-qr',
          ),
        ),
      ],
      title: switch (widget.kind) {
        RequestListKind.verify => 'Verify',
        RequestListKind.confirm => 'Final confirmation',
        RequestListKind.all => 'Requests',
      },
      isRoleTab: widget.isRoleTab,
      alwaysShowBack: true,
      backFallback:
          ref.watch(authControllerProvider).profile?.role.homePath ?? '/',
      child: _master(
        RefreshIndicator(
          onRefresh: _refresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverPadding(
                padding: AppTheme.requestListPadding,
                sliver: ref
                    .watch(analyticsTermsProvider)
                    .when(
                      skipLoadingOnRefresh: true,
                      loading: () => const SliverToBoxAdapter(
                        child: LoadingSkeleton(label: 'Loading academic terms'),
                      ),
                      error: (e, _) => SliverToBoxAdapter(child: _error(e)),
                      data: (terms) {
                        if (terms.isEmpty) {
                          return const SliverToBoxAdapter(
                            child: EmptyState(title: 'No academic terms yet'),
                          );
                        }
                        final term = terms.firstWhere(
                          (t) => t['academic_term_id'] == _termId,
                          orElse: () => terms.first,
                        );
                        final id = term['academic_term_id'] as String;
                        final termName = term['term_name'] as String;
                        final filter = (kind: widget.kind, termId: id);
                        return SliverMainAxisGroup(
                          slivers: [
                            SliverToBoxAdapter(
                              child: RequestListHeader(
                                search: _search,
                                onSearch: () => setState(() {}),
                                terms: terms,
                                termId: id,
                                studentType: _studentType,
                                onFilters: (termId, kind) => setState(() {
                                  _termId = termId;
                                  _studentType = kind;
                                }),
                                statusOptions:
                                    widget.kind == RequestListKind.all
                                    ? {
                                        'all': 'All',
                                        'submitted': 'To verify',
                                        'in_progress': 'In progress',
                                        'awaiting_final_confirmation':
                                            'To confirm',
                                        'completed': 'Completed',
                                        'released': 'Released',
                                        'rejected': 'Rejected',
                                        'voided': 'Voided',
                                      }
                                    : const {},
                                status: _status,
                                onStatus: (value) =>
                                    setState(() => _status = value),
                              ),
                            ),
                            ref
                                .watch(executiveRequestsProvider(filter))
                                .when(
                                  skipLoadingOnRefresh: true,
                                  loading: () => const SliverToBoxAdapter(
                                    child: LoadingSkeleton(
                                      label: 'Loading requests',
                                    ),
                                  ),
                                  error: (e, _) =>
                                      SliverToBoxAdapter(child: _error(e)),
                                  data: (all) {
                                    final query = _search.text
                                        .trim()
                                        .toLowerCase();
                                    final rows = all
                                        .where(
                                          (row) =>
                                              (widget.kind ==
                                                      RequestListKind.all ||
                                                  (row.data['academic_terms']
                                                          as Map?)?['name'] ==
                                                      termName) &&
                                              (_status == 'all' &&
                                                      row.displayStatus !=
                                                          'voided' ||
                                                  row.displayStatus ==
                                                      _status) &&
                                              (_studentType == null ||
                                                  row.studentKind ==
                                                      _studentType) &&
                                              [
                                                row.name,
                                                row.data['student_id'] ?? '',
                                                row.reference,
                                              ].any(
                                                (value) => value
                                                    .toString()
                                                    .toLowerCase()
                                                    .contains(query),
                                              ),
                                        )
                                        .toList();
                                    if (widget.kind != RequestListKind.all) {
                                      rows.sort(compareRegistrarQueueRows);
                                    }
                                    final now = DateTime.now();
                                    return SliverMainAxisGroup(
                                      slivers: [
                                        SliverToBoxAdapter(
                                          child: Padding(
                                            padding:
                                                AppTheme.requestHeaderPadding,
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child: Text.rich(
                                                    TextSpan(
                                                      children: [
                                                        TextSpan(
                                                          text:
                                                              '${rows.length} ${rows.length == 1 ? 'request' : 'requests'}',
                                                        ),
                                                        TextSpan(
                                                          text: ' · $termName',
                                                        ),
                                                      ],
                                                    ),
                                                    style: AppTheme
                                                        .requestMetadata,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                CsvExportButton(
                                                  key: ValueKey((
                                                    filter,
                                                    _status,
                                                    query,
                                                    _studentType,
                                                  )),
                                                  iconOnly: true,
                                                  filename:
                                                      'clearance-${widget.kind.name}-$id.csv',
                                                  load: () async {
                                                    requestListIdentity(
                                                      ref.read(
                                                        authControllerProvider,
                                                      ),
                                                    );
                                                    return requestsCsv(
                                                      termName,
                                                      rows,
                                                    );
                                                  },
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        if (rows.isEmpty &&
                                            sizeClass(context) !=
                                                AppSizeClass.expanded)
                                          const SliverToBoxAdapter(
                                            child: EmptyState(
                                              title: 'No matching requests',
                                              message:
                                                  'Try another search, status or academic term.',
                                            ),
                                          ),
                                        if (sizeClass(context) ==
                                            AppSizeClass.expanded)
                                          SliverToBoxAdapter(
                                            child: AppDataTable(
                                              headers: const [
                                                'Student',
                                                'Reference',
                                                'Program',
                                                'Type',
                                                'Status',
                                                'Submitted',
                                              ],
                                              rows: [
                                                for (final row in rows)
                                                  [
                                                    row.name,
                                                    row.reference,
                                                    row.programCode(codes),
                                                    row.studentTypeLabel,
                                                    RequestRow.statusLabel(
                                                      row.displayStatus,
                                                    ),
                                                    displayDate(
                                                      row.data['submitted_at']
                                                          as String?,
                                                    ),
                                                  ],
                                              ],
                                              columnWidths: const {
                                                1: 170,
                                                2: 90,
                                                3: 110,
                                                4: 120,
                                                5: 120,
                                              },
                                              hideBelow: const {3: 810, 5: 810},
                                              selectedRow: rows.indexWhere(
                                                (row) =>
                                                    row.data['id'] ==
                                                    _selectedId,
                                              ),
                                              cellBuilder: (i, column) {
                                                final row = rows[i];
                                                if (column == 1) {
                                                  return SelectableText(
                                                    row.reference,
                                                    style: AppTheme
                                                        .requestRowReference,
                                                  );
                                                }
                                                if (column == 4) {
                                                  return FittedBox(
                                                    fit: BoxFit.scaleDown,
                                                    alignment:
                                                        Alignment.centerLeft,
                                                    child: StatusIndicator(
                                                      status: row.displayStatus,
                                                      label:
                                                          RequestRow.statusLabel(
                                                            row.displayStatus,
                                                          ),
                                                    ),
                                                  );
                                                }
                                                final values = [
                                                  row.name,
                                                  row.reference,
                                                  row.programCode(codes),
                                                  row.studentTypeLabel,
                                                  '',
                                                  displayDate(
                                                    row.data['submitted_at']
                                                        as String?,
                                                  ),
                                                ];
                                                return Tooltip(
                                                  message: values[column],
                                                  child: Text(
                                                    values[column],
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: AppTheme
                                                        .requestMetadata,
                                                  ),
                                                );
                                              },
                                              onTap: (i) =>
                                                  _open(rows[i], termName),
                                            ),
                                          )
                                        else
                                          SliverList.builder(
                                            itemCount: rows.length,
                                            itemBuilder: (context, index) {
                                              final row = rows[index];
                                              return RequestRow(
                                                name: row.name,
                                                reference: row.reference,
                                                program: row.programCode(codes),
                                                studentType:
                                                    row.studentTypeLabel,
                                                status: row.displayStatus,
                                                waitingLabel:
                                                    widget.kind ==
                                                        RequestListKind.all
                                                    ? null
                                                    : registrarWaitingLabel(
                                                        registrarActionableAt(
                                                          row,
                                                        ),
                                                        now,
                                                      ),
                                                overdue:
                                                    widget.kind !=
                                                        RequestListKind.all &&
                                                    registrarQueueOverdue(
                                                      registrarActionableAt(
                                                        row,
                                                      ),
                                                      now,
                                                    ),
                                                onTap: () =>
                                                    _open(row, termName),
                                              );
                                            },
                                          ),
                                      ],
                                    );
                                  },
                                ),
                          ],
                        );
                      },
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _master(Widget master) => LayoutBuilder(
    builder: (context, constraints) {
      _showDetail =
          MediaQuery.sizeOf(context).width >= 1100 &&
          constraints.maxWidth >= 1101;
      if (!_showDetail) return master;
      return MasterDetailLayout(
        master: master,
        detail: _selectedId == null
            ? const Center(child: Text('Select a request to view details'))
            : RequestDetailScreen(
                key: ValueKey(_selectedId),
                requestId: _selectedId,
                onClosed: () {
                  setState(() => _selectedId = null);
                  _refresh();
                },
              ),
      );
    },
  );
}
