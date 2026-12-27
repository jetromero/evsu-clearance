import '../../core/widgets/responsive_layout.dart';
import '../../core/utils/app_haptics.dart';
import '../../core/widgets/design_widgets.dart';
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/staff_profile.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_select_field.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/loading_skeleton.dart';
import '../../core/widgets/secondary_button.dart';
import '../../core/widgets/section_header.dart';
import '../data/analytics_repository.dart';
import '../data/analytics_csv.dart';
import '../../core/widgets/csv_export_button.dart';

class AnalyticsScreen extends ConsumerStatefulWidget {
  const AnalyticsScreen({super.key, this.isRoleTab = false});
  final bool isRoleTab;

  @override
  ConsumerState<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends ConsumerState<AnalyticsScreen> {
  String? _termId;

  Future<void> _refresh() async {
    ref.invalidate(analyticsTermsProvider);
    ref.invalidate(analyticsDataProvider);
    try {
      final terms = await ref.read(analyticsTermsProvider.future);
      if (!mounted || terms.isEmpty) return;
      final id = terms.any((t) => t['academic_term_id'] == _termId)
          ? _termId!
          : terms.first['academic_term_id'] as String;
      await ref.read(analyticsDataProvider(id).future);
    } catch (_) {
      // The affected section displays its error and Retry action.
    }
  }

  Widget _error(Object error, VoidCallback retry) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      InlineMessage(userMessage(error), isError: true),
      SecondaryButton(label: 'Retry', onPressed: retry),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(authControllerProvider).profile?.role;
    final desktop = sizeClass(context) == AppSizeClass.expanded;
    return AccountScaffold(
      title: 'Analytics',
      actions: [
        if (desktop)
          IconButton(
            tooltip: 'Refresh',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
      ],
      isRoleTab: widget.isRoleTab,
      alwaysShowBack: true,
      backFallback: role == StaffRole.admin ? '/admin' : '/registrar',
      child: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                padding: AppTheme.screenPadding,
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  SectionHeader(
                    title: 'Executive overview',
                    subtitle: desktop
                        ? 'Shifting and transfer requests by academic term.'
                        : 'Shifting and transfer requests by academic term. Pull down to refresh.',
                  ),
                  const SizedBox(height: 24),
                  ref
                      .watch(analyticsTermsProvider)
                      .when(
                        skipLoadingOnRefresh: true,
                        loading: () => const LoadingSkeleton(
                          label: 'Loading academic terms',
                        ),
                        error: (error, _) => _error(error, _refresh),
                        data: (terms) {
                          if (terms.isEmpty) {
                            return const EmptyState(
                              title: 'No academic terms yet',
                              message:
                                  'Analytics will appear once academic terms are set up.',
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
                              if (desktop)
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    SizedBox(
                                      width: 320,
                                      child: AppSelectField<String>(
                                        label: 'Academic term',
                                        initialValue: id,
                                        options: [
                                          for (final t in terms)
                                            AppSelectOption(
                                              value:
                                                  t['academic_term_id']
                                                      as String,
                                              label: t['term_name'] as String,
                                            ),
                                        ],
                                        onChanged: (value) {
                                          if (value == null || value == id) {
                                            return;
                                          }
                                          AppHaptics.lightImpact();
                                          setState(() => _termId = value);
                                        },
                                      ),
                                    ),
                                    const Spacer(),
                                    CsvExportButton(
                                      key: ValueKey(id),
                                      compact: true,
                                      filename: 'clearance-analytics-$id.csv',
                                      load: () async => analyticsCsv(
                                        term,
                                        await ref.read(
                                          analyticsDataProvider(id).future,
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              else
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
                                  onChanged: (value) {
                                    if (value == null || value == id) return;
                                    AppHaptics.lightImpact();
                                    setState(() => _termId = value);
                                  },
                                ),
                              const SizedBox(height: 12),
                              Text(
                                'All request statuses are included. Resubmissions of the same request count once.',
                                style: AppTheme.chartLabel,
                              ),
                              const SizedBox(height: 24),
                              ref
                                  .watch(analyticsDataProvider(id))
                                  .when(
                                    skipLoadingOnRefresh: true,
                                    loading: () => const LoadingSkeleton(
                                      label: 'Loading analytics',
                                      cards: 3,
                                    ),
                                    error: (error, _) => _error(
                                      error,
                                      () => ref.invalidate(
                                        analyticsDataProvider(id),
                                      ),
                                    ),
                                    data: (data) => Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        if (!desktop)
                                          CsvExportButton(
                                            key: ValueKey(id),
                                            filename:
                                                'clearance-analytics-$id.csv',
                                            load: () async =>
                                                analyticsCsv(term, data),
                                          ),
                                        const SizedBox(height: 12),
                                        SummaryCard(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              Text(
                                                term['term_name'] as String,
                                                style: Theme.of(
                                                  context,
                                                ).textTheme.titleLarge,
                                              ),
                                              const SizedBox(height: 12),
                                              Wrap(
                                                spacing: 32,
                                                runSpacing: 12,
                                                children: [
                                                  _Metric(
                                                    label: 'Shiftees',
                                                    value:
                                                        '${term['shiftees']}',
                                                  ),
                                                  _Metric(
                                                    label: 'Transferees',
                                                    value:
                                                        '${term['transferees']}',
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 24),
                                        if (data.requestCount <
                                            minimumAnalyticsRequests)
                                          const EmptyState(
                                            title: 'Not enough data yet',
                                            message:
                                                'Charts appear after at least 3 shifting or transfer requests for this term. Counts and CSV are still available.',
                                          )
                                        else ...[
                                          ResponsiveGrid(
                                            children: [
                                              _ProgramChart(
                                                rows: data.programs,
                                              ),
                                              if (data.reasons.isEmpty)
                                                const EmptyState(
                                                  title:
                                                      'No survey responses yet',
                                                )
                                              else
                                                _ReasonsChart(
                                                  rows: data.reasons,
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 24),
                                          if (data.destinations.isEmpty)
                                            const EmptyState(
                                              title:
                                                  'No destination courses yet',
                                              message:
                                                  'Destination mapping applies to shiftees only.',
                                            )
                                          else
                                            _DestinationTable(
                                              rows: data.destinations,
                                            ),
                                        ],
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
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: AppTheme.chartLabel),
      Text(value, style: Theme.of(context).textTheme.headlineMedium),
    ],
  );
}

class _Legend extends StatelessWidget {
  const _Legend({required this.index, required this.label});
  final int index;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        Icons.circle,
        size: 12,
        color: AppTheme.chartColors[index % AppTheme.chartColors.length],
      ),
      const SizedBox(width: 6),
      Flexible(child: Text(label, style: AppTheme.chartLabel)),
    ],
  );
}

class _ProgramChart extends StatelessWidget {
  const _ProgramChart({required this.rows});
  final List<AnalyticsRow> rows;

  @override
  Widget build(BuildContext context) {
    final peak = rows.fold<double>(
      0,
      (value, r) => math.max(
        value,
        math.max(
          (r['shiftees'] as num).toDouble(),
          (r['transferees'] as num).toDouble(),
        ),
      ),
    );
    final interval = math.max(1, (peak / 4).ceil()).toDouble();
    return AppCard(
      title: 'Requests by program',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Wrap(
            spacing: 16,
            runSpacing: 8,
            children: [
              _Legend(index: 0, label: 'Shiftees'),
              _Legend(index: 1, label: 'Transferees'),
            ],
          ),
          const SizedBox(height: 16),
          Text('Tap a bar for its count.', style: AppTheme.chartLabel),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: sizeClass(context) == AppSizeClass.expanded
                  ? const NeverScrollableScrollPhysics()
                  : null,
              child: SizedBox(
                width: sizeClass(context) == AppSizeClass.expanded
                    ? constraints.maxWidth
                    : math.max(constraints.maxWidth, rows.length * 96.0 + 40),
                height: 240,
                child: BarChart(
                  BarChartData(
                    minY: 0,
                    maxY: (peak / interval).ceil() * interval + interval,
                    borderData: FlBorderData(show: false),
                    gridData: FlGridData(
                      drawVerticalLine: false,
                      horizontalInterval: interval,
                      getDrawingHorizontalLine: (_) =>
                          const FlLine(color: AppTheme.border, strokeWidth: 1),
                    ),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          interval: interval,
                          reservedSize: 40,
                          getTitlesWidget: (value, _) => Text(
                            value.toInt().toString(),
                            style: AppTheme.chartLabel,
                          ),
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 36,
                          getTitlesWidget: (value, _) {
                            final index = value.toInt();
                            return Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                index >= 0 && index < rows.length
                                    ? rows[index]['program_code'] as String
                                    : '',
                                style: AppTheme.chartLabel,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    barTouchData: BarTouchData(
                      touchTooltipData: BarTouchTooltipData(
                        getTooltipColor: (_) => AppTheme.chartTooltipColor,
                        fitInsideHorizontally: true,
                        fitInsideVertically: true,
                        getTooltipItem: (group, _, rod, rodIndex) => BarTooltipItem(
                          '${rows[group.x]['program_code']}\n${rodIndex == 0 ? 'Shiftees' : 'Transferees'}: ${rod.toY.toInt()}',
                          AppTheme.chartTooltip,
                        ),
                      ),
                    ),
                    barGroups: [
                      for (var i = 0; i < rows.length; i++)
                        BarChartGroupData(
                          x: i,
                          barsSpace: 6,
                          barRods: [
                            for (var j = 0; j < 2; j++)
                              BarChartRodData(
                                toY:
                                    (rows[i][j == 0
                                                ? 'shiftees'
                                                : 'transferees']
                                            as num)
                                        .toDouble(),
                                width: 16,
                                color: AppTheme.chartColors[j],
                                borderRadius: AppTheme.chartBarRadius,
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Exact values and full program names also make the chart accessible.
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                '${row['program_code']} · ${row['program_name']}\n${row['shiftees']} shiftees · ${row['transferees']} transferees',
                style: AppTheme.chartLabel,
              ),
            ),
        ],
      ),
    );
  }
}

class _ReasonsChart extends StatelessWidget {
  const _ReasonsChart({required this.rows});
  final List<AnalyticsRow> rows;
  @override
  Widget build(BuildContext context) {
    final total = rows.fold<int>(
      0,
      (sum, r) => sum + (r['request_count'] as num).toInt(),
    );
    return AppCard(
      title: 'Top reasons',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Shiftees and transferees combined · $total responses',
            style: AppTheme.chartLabel,
          ),
          SizedBox(
            height: 220,
            child: BarChart(
              BarChartData(
                rotationQuarterTurns: 1,
                alignment: BarChartAlignment.spaceAround,
                titlesData: const FlTitlesData(show: false),
                borderData: FlBorderData(show: false),
                gridData: const FlGridData(show: false),
                barGroups: [
                  for (var i = 0; i < rows.length; i++)
                    BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: (rows[i]['request_count'] as num).toDouble(),
                          width: 18,
                          color: AppTheme
                              .chartColors[i % AppTheme.chartColors.length],
                          borderRadius: AppTheme.chartBarRadius,
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          for (var i = 0; i < rows.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: _Legend(
                index: i,
                label:
                    '${rows[i]['reason_label']} · ${rows[i]['request_count']} (${((rows[i]['request_count'] as num) / total * 100).toStringAsFixed(1)}%)',
              ),
            ),
          const SizedBox(height: 8),
          Text(
            '“Other” responses are grouped together; personal written answers are kept private.',
            style: AppTheme.chartLabel,
          ),
        ],
      ),
    );
  }
}

class _DestinationTable extends StatelessWidget {
  const _DestinationTable({required this.rows});
  final List<AnalyticsRow> rows;
  @override
  Widget build(BuildContext context) => AppCard(
    title: 'Destination courses',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Shiftees only · swipe across to see all columns.',
          style: AppTheme.chartLabel,
        ),
        const SizedBox(height: 12),
        if (sizeClass(context) != AppSizeClass.expanded)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingTextStyle: AppTheme.chartValue,
              dataTextStyle: AppTheme.chartLabel,
              horizontalMargin: 0,
              columnSpacing: 24,
              dataRowMinHeight: 64,
              dataRowMaxHeight: 100,
              columns: const [
                DataColumn(label: Text('From program')),
                DataColumn(label: Text('Destination course')),
                DataColumn(label: Text('Department')),
                DataColumn(label: Text('Requests'), numeric: true),
              ],
              rows: [
                for (final r in rows)
                  DataRow(
                    cells: [
                      DataCell(
                        SizedBox(
                          width: 160,
                          child: Text(
                            '${r['source_code']}\n${r['source_name']}',
                          ),
                        ),
                      ),
                      DataCell(
                        SizedBox(
                          width: 180,
                          child: Text(
                            '${r['destination_code']}\n${r['destination_name']}',
                          ),
                        ),
                      ),
                      DataCell(
                        SizedBox(
                          width: 160,
                          child: Text(r['destination_department'] as String),
                        ),
                      ),
                      DataCell(Text('${r['request_count']}')),
                    ],
                  ),
              ],
            ),
          )
        else
          AppDataTable(
            headers: const ['From', 'Destination', 'Department', 'Requests'],
            rows: [
              for (final r in rows)
                [
                  '${r['source_code']}',
                  '${r['destination_name']}',
                  '${r['destination_department'] ?? r['department_name'] ?? ''}',
                  '${r['request_count'] ?? r['requests'] ?? 0}',
                ],
            ],
            onTap: (_) {},
            height: 320,
          ),
      ],
    ),
  );
}
