import 'package:flutter/material.dart';

/// Horizontally scrollable filters stay compact on narrow phones.
class ListFilterChips<T> extends StatelessWidget {
  const ListFilterChips({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final entry in options.entries) ...[
          FilterChip(
            label: Text(entry.value),
            selected: value == entry.key,
            onSelected: (_) => onChanged(entry.key),
          ),
          const SizedBox(width: 8),
        ],
      ],
    ),
  );
}
