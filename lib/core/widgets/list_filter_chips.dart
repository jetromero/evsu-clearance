import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Horizontally scrollable filters stay compact on narrow phones.
class ListFilterChips<T> extends StatefulWidget {
  const ListFilterChips({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.fadeEdges = false,
  });
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool fadeEdges;

  @override
  State<ListFilterChips<T>> createState() => _ListFilterChipsState<T>();
}

class _ListFilterChipsState<T> extends State<ListFilterChips<T>> {
  bool _left = false, _right = false;

  void _updateFade(ScrollMetrics metrics) {
    final left = metrics.extentBefore > 1;
    final right = metrics.extentAfter > 1;
    if (left != _left || right != _right) {
      setState(() {
        _left = left;
        _right = right;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width >= AppTheme.expandedBreakpoint) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in widget.options.entries)
              FilterChip(
                label: Text(entry.value),
                selected: widget.value == entry.key,
                onSelected: (_) => widget.onChanged(entry.key),
              ),
          ],
        ),
      );
    }
    final chips = Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final entry in widget.options.entries) ...[
              FilterChip(
                label: Text(entry.value),
                selected: widget.value == entry.key,
                onSelected: (_) => widget.onChanged(entry.key),
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ),
    );
    if (!widget.fadeEdges) return chips;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        _updateFade(notification.metrics);
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          _updateFade(notification.metrics);
          return false;
        },
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => AppTheme.requestChipFade(
            left: _left,
            right: _right,
          ).createShader(bounds),
          child: chips,
        ),
      ),
    );
  }
}

typedef FilterChipRow<T> = ListFilterChips<T>;
