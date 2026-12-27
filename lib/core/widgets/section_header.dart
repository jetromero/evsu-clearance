import 'package:flutter/material.dart';
import 'account_scaffold.dart';
import 'responsive_layout.dart';

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.compact = false,
    this.textAlign = TextAlign.start,
  });

  final String title;
  final String? subtitle;
  final bool compact;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    final page = context.findAncestorWidgetOfExactType<AccountScaffold>();
    final duplicate =
        sizeClass(context) == AppSizeClass.expanded &&
        page?.showSignOut == true &&
        !compact &&
        (title == page?.title ||
            const {
              'Staff accounts',
              'Pending requests',
              'Executive overview',
            }.contains(title));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!duplicate)
          Text(
            title,
            textAlign: textAlign,
            style: compact ? type.titleLarge : type.headlineMedium,
          ),
        if (subtitle != null) ...[
          const SizedBox(height: 6),
          Text(subtitle!, textAlign: textAlign, style: type.bodyMedium),
        ],
      ],
    );
  }
}
