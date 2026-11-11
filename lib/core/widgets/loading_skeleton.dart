import 'package:flutter/material.dart';

import 'design_widgets.dart';
import 'app_card.dart';

/// Static placeholders respect reduced motion and never delay loaded content.
class LoadingSkeleton extends StatelessWidget {
  const LoadingSkeleton({super.key, this.label = 'Loading', this.cards = 2});
  final String label;
  final int cards;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    liveRegion: true,
    child: ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < cards; i++) ...[
            if (i > 0) const SizedBox(height: 16),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FractionallySizedBox(
                    widthFactor: 0.6,
                    child: SkeletonBox(height: 24),
                  ),
                  const SizedBox(height: 16),
                  SkeletonBox(height: 12),
                  const SizedBox(height: 8),
                  FractionallySizedBox(
                    widthFactor: 0.8,
                    child: SkeletonBox(height: 12),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    ),
  );
}
