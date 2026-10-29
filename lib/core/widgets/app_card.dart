import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'section_header.dart';

class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.title,
    this.padding = AppTheme.cardPadding,
  });

  final Widget child;
  final String? title;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            SectionHeader(title: title!, compact: true),
            const SizedBox(height: 12),
          ],
          child,
        ],
      ),
    ),
  );
}
