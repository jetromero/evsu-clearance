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
      constraints: BoxConstraints(maxWidth: student ? 560 : 1200),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

class SideNavRail extends StatelessWidget {
  const SideNavRail({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
  });
  final List<NavigationDestination> items;
  final int selected;
  final ValueChanged<int> onSelected;
  @override
  Widget build(BuildContext context) => Container(
    width: 240,
    decoration: AppTheme.sidePanelDecoration,
    child: SafeArea(
      child: Column(
        children: [
          const Padding(padding: EdgeInsets.all(24), child: EvsuLogo(size: 56)),
          const Text('EVSU Clearance'),
          const SizedBox(height: 24),
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: AppFocusRing(
                child: ListTile(
                  selected: selected == i,
                  selectedTileColor: AppTheme.surfaceCard,
                  leading: items[i].icon,
                  title: Text(items[i].label),
                  onTap: () => onSelected(i),
                ),
              ),
            ),
        ],
      ),
    ),
  );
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
    builder: (_, c) => Row(
      children: [
        SizedBox(
          width: c.maxWidth >= 1000 ? 420 : c.maxWidth * .43,
          child: master,
        ),
        const VerticalDivider(width: 1),
        Expanded(child: detail),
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
  });
  final List<String> headers;
  final List<List<String>> rows;
  final ValueChanged<int> onTap;
  final double height;
  @override
  State<AppDataTable> createState() => _AppDataTableState();
}

class _AppDataTableState extends State<AppDataTable> {
  int? _sort;
  bool _ascending = true;
  Widget cells(List<String> values, {bool header = false}) => Row(
    children: [
      for (final v in values)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              v,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: header ? AppTheme.requestMetadata : null,
            ),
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
    return SizedBox(
      height: widget.height,
      child: Column(
        children: [
          SizedBox(
            height: 48,
            child: Row(
              children: [
                for (var i = 0; i < widget.headers.length; i++)
                  Expanded(
                    child: TextButton(
                      onPressed: () => setState(() {
                        _ascending = _sort == i ? !_ascending : true;
                        _sort = i;
                      }),
                      child: Text(
                        widget.headers[i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              itemCount: order.length,
              itemBuilder: (_, i) => AppFocusRing(
                child: InkWell(
                  onTap: () => widget.onTap(order[i]),
                  child: Container(
                    height: 48,
                    decoration: AppTheme.tableRowDecoration,
                    child: cells(widget.rows[order[i]]),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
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
