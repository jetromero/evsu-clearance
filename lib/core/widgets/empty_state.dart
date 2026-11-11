import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    this.message,
    this.icon = Icons.inbox_outlined,
  });
  final String title;
  final String? message;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
    padding: AppTheme.screenPadding,
    child: Column(
      children: [
        Icon(icon, size: 32),
        const SizedBox(height: 12),
        Text(title, style: AppTheme.listRowTitle, textAlign: TextAlign.center),
        if (message != null) ...[
          const SizedBox(height: 8),
          Text(
            message!,
            style: AppTheme.requestProgram,
            textAlign: TextAlign.center,
          ),
        ],
      ],
    ),
  );
}
