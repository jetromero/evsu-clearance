import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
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
                    child: Container(
                      height: 24,
                      decoration: AppTheme.skeletonDecoration(context),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    height: 12,
                    decoration: AppTheme.skeletonDecoration(context),
                  ),
                  const SizedBox(height: 8),
                  FractionallySizedBox(
                    widthFactor: 0.8,
                    child: Container(
                      height: 12,
                      decoration: AppTheme.skeletonDecoration(context),
                    ),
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
