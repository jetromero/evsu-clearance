import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'design_widgets.dart';
import 'evsu_logo.dart';

enum AppSizeClass { compact, medium, expanded }

AppSizeClass sizeClass(BuildContext context) {
  final w = MediaQuery.sizeOf(context).width;
  return w < 600
      ? AppSizeClass.compact
      : w < 840
      ? AppSizeClass.medium
      : AppSizeClass.expanded;
}

class AdaptiveShell extends StatelessWidget {
  const AdaptiveShell({super.key, required this.child, this.student = false});
  final Widget child;
  final bool student;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: student ? 560 : 1600),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

/// Loaded during startup, before any rail is painted. Device preference only.
abstract final class RailPreferences {
  static bool? collapsed;
  static Future<void> load() async {
    try {
      collapsed = (await SharedPreferences.getInstance()).getBool(
        'desktop_rail_collapsed',
      );
    } catch (_) {
      collapsed = null;
    }
  }
}

class SideNavRail extends StatefulWidget {
  const SideNavRail({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    this.counts = const [],
  });
  final List<NavigationDestination> items;
  final List<int> counts;
  final int selected;
  final ValueChanged<int> onSelected;
  @override
  State<SideNavRail> createState() => _SideNavRailState();
}

class _SideNavRailState extends State<SideNavRail> {
  bool? _collapsed;
  @override
  void initState() {
    super.initState();
    _collapsed = RailPreferences.collapsed;
  }

  Future<void> _toggle(bool collapsed) async {
    Tooltip.dismissAllToolTips();
    RailPreferences.collapsed = !collapsed;
    setState(() => _collapsed = !collapsed);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('desktop_rail_collapsed', !collapsed);
    } catch (_) {
      /* The current choice still works when storage is unavailable. */
    }
  }

  @override
  Widget build(BuildContext context) {
    final collapsed = _collapsed ?? MediaQuery.sizeOf(context).width < 1100;
    // Shell routes sit above page Scaffolds. Supply Material's themed text
    // context here rather than inheriting Flutter's fallback error text style.
    return Material(
      type: MaterialType.transparency,
      child: AnimatedContainer(
        duration: AppTheme.motion,
        width: collapsed ? 72 : 240,
        decoration: AppTheme.sidePanelDecoration,
        child: ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: collapsed ? 72 : 240,
            maxWidth: collapsed ? 72 : 240,
            child: SafeArea(
              child: Column(
                children: [
                  SizedBox(
                    height: 44,
                    child: IconButton(
                      tooltip: collapsed
                          ? 'Expand navigation'
                          : 'Collapse navigation',
                      onPressed: () => _toggle(collapsed),
                      icon: Icon(collapsed ? Icons.menu : Icons.menu_open),
                    ),
                  ),
                  if (!collapsed) ...[
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: EvsuLogo(size: 56),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        'EVSU Clearance',
                        style: AppTheme.railBrand,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  for (var i = 0; i < widget.items.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Tooltip(
                        message: collapsed ? widget.items[i].label : '',
                        child: AppFocusRing(
                          child: Material(
                            color: widget.selected == i
                                ? AppTheme.surfaceCard
                                : AppTheme.canvas,
                            borderRadius: AppTheme.railItemRadius,
                            child: InkWell(
                              borderRadius: AppTheme.railItemRadius,
                              hoverColor: AppTheme.surfaceSoft,
                              onTap: () => widget.onSelected(i),
                              child: SizedBox(
                                height: 48,
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 48,
                                      height: 48,
                                      child: Stack(
                                        alignment: Alignment.center,
                                        children: [
                                          IconTheme(
                                            data: IconThemeData(
                                              color: widget.selected == i
                                                  ? AppTheme.maroon
                                                  : AppTheme.muted,
                                            ),
                                            child: widget.items[i].icon,
                                          ),
                                          if (widget.counts.length > i &&
                                              widget.counts[i] > 0)
                                            Positioned(
                                              top: 2,
                                              right: 0,
                                              child: collapsed
                                                  ? Container(
                                                      width: 6,
                                                      height: 6,
                                                      decoration:
                                                          AppTheme.railCountDot,
                                                    )
                                                  : ConstrainedBox(
                                                      constraints:
                                                          const BoxConstraints(
                                                            maxWidth: 30,
                                                          ),
                                                      child: FittedBox(
                                                        fit: BoxFit.scaleDown,
                                                        child: BadgeMaroon(
                                                          label:
                                                              '${widget.counts[i]}',
                                                        ),
                                                      ),
                                                    ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (!collapsed) ...[
                                      Expanded(
                                        child: Text(
                                          widget.items[i].label,
                                          style: AppTheme.railLabel,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MasterDetailLayout extends StatelessWidget {
  const MasterDetailLayout({
    super.key,
    required this.master,
    required this.detail,
  });
  final Widget master, detail;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, c) => c.maxWidth < 1101
        ? master
        : Row(
            children: [
              SizedBox(width: c.maxWidth - 521, child: master),
              const VerticalDivider(width: 1),
              SizedBox(width: 520, child: detail),
            ],
          ),
  );
}

class AppDialogOrPanel extends StatelessWidget {
  const AppDialogOrPanel({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Dialog(
    constraints: AppTheme.modalConstraints,
    clipBehavior: Clip.antiAlias,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .85,
      ),
      child: child,
    ),
  );
}

/// Fixed-width viewport, flexible columns, vertically scrolling rows and sticky header.
/// Rows remain keyboard accessible; no horizontal scroll view is created.
class AppDataTable extends StatefulWidget {
  const AppDataTable({
    super.key,
    required this.headers,
    required this.rows,
    required this.onTap,
    this.height = 480,
    this.cellBuilder,
    this.columnWidths = const {},
    this.selectedRow,
    this.onMore,
    this.rowHeight = 56,
    this.hideBelow = const {},
    this.emptyMessage = 'No matching requests',
  });
  final Map<int, double> hideBelow;
  final String emptyMessage;
  final List<String> headers;
  final List<List<String>> rows;
  final ValueChanged<int> onTap;
  final ValueChanged<int>? onMore;
  final Widget Function(int row, int column)? cellBuilder;
  final Map<int, double> columnWidths;
  final int? selectedRow;
  final double height, rowHeight;
  @override
  State<AppDataTable> createState() => _AppDataTableState();
}

class _AppDataTableState extends State<AppDataTable> {
  int? _sort;
  bool _ascending = true;
  Widget column(int i, Widget child) {
    final padded = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: child,
    );
    return widget.columnWidths.containsKey(i)
        ? SizedBox(width: widget.columnWidths[i], child: padded)
        : Expanded(child: padded);
  }

  List<int> _columns = [];
  Widget cells(int row) => Row(
    children: [
      for (final i in _columns)
        column(
          i,
          widget.cellBuilder?.call(row, i) ??
              Tooltip(
                message: widget.rows[row][i],
                child: Text(
                  widget.rows[row][i],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
        ),
      if (widget.onMore != null)
        SizedBox(
          width: 44,
          child: IconButton(
            tooltip: 'More actions',
            icon: const Icon(Icons.more_horiz),
            onPressed: () => widget.onMore!(row),
          ),
        ),
    ],
  );
  @override
  Widget build(BuildContext context) {
    final order = List.generate(widget.rows.length, (i) => i);
    if (_sort != null) {
      order.sort(
        (a, b) =>
            widget.rows[a][_sort!].compareTo(widget.rows[b][_sort!]) *
            (_ascending ? 1 : -1),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        _columns = List.generate(widget.headers.length, (i) => i)
            .where((i) => constraints.maxWidth >= (widget.hideBelow[i] ?? 0))
            .toList();
        return SizedBox(
          height: widget.height,
          child: Column(
            children: [
              SizedBox(
                height: 48,
                child: Row(
                  children: [
                    for (final i in _columns)
                      column(
                        i,
                        AppFocusRing(
                          child: InkWell(
                            onTap: () => setState(() {
                              _ascending = _sort == i ? !_ascending : true;
                              _sort = i;
                            }),
                            child: SizedBox(
                              height: 48,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        widget.headers[i],
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTheme.requestMetadata,
                                      ),
                                    ),
                                    if (_sort == i)
                                      Icon(
                                        _ascending
                                            ? Icons.arrow_upward
                                            : Icons.arrow_downward,
                                        size: 14,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (widget.onMore != null) const SizedBox(width: 44),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: order.isEmpty
                    ? Center(
                        child: Text(
                          widget.emptyMessage,
                          style: AppTheme.requestProgram,
                        ),
                      )
                    : ListView.builder(
                        itemCount: order.length,
                        itemBuilder: (_, i) => AppFocusRing(
                          child: Material(
                            color: widget.selectedRow == order[i]
                                ? AppTheme.surfaceCard
                                : AppTheme.canvas,
                            child: InkWell(
                              hoverColor: AppTheme.surfaceSoft,
                              onTap: () => widget.onTap(order[i]),
                              child: Container(
                                height: widget.rowHeight,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                decoration: AppTheme.tableRowDecoration,
                                child: cells(order[i]),
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class ResponsiveGrid extends StatelessWidget {
  const ResponsiveGrid({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, c) {
      final columns =
          sizeClass(context) == AppSizeClass.expanded && c.maxWidth >= 600
          ? 2
          : 1;
      return Wrap(
        spacing: 16,
        runSpacing: 16,
        children: [
          for (final child in children)
            SizedBox(
              width: (c.maxWidth - (columns - 1) * 16) / columns,
              child: child,
            ),
        ],
      );
    },
  );
}
