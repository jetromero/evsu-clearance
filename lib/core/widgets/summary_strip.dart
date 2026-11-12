import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'design_widgets.dart';

class SummaryFigure {
  const SummaryFigure(this.label, this.value, {this.hint});
  final String label, value;
  final String? hint;
}

class SummaryStrip extends StatelessWidget {
  const SummaryStrip({super.key, required this.figures});
  final List<SummaryFigure> figures;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final figure in figures) ...[
          Expanded(
            child: SummaryCard(
              padding: AppTheme.summaryRowPadding,
              child: Tooltip(
                message: figure.hint ?? figure.label,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      figure.value,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(
                      figure.label,
                      style: AppTheme.requestTerm,
                      textAlign: TextAlign.center,
                    ),
                    if (figure.hint != null)
                      Text(
                        figure.hint!,
                        style: Theme.of(context).textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (figure != figures.last) const SizedBox(width: 8),
        ],
      ],
    ),
  );
}
