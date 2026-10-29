import 'package:flutter/material.dart';

import 'app_card.dart';
import 'section_header.dart';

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
  Widget build(BuildContext context) => AppCard(
    child: Column(
      children: [
        Icon(icon, size: 32),
        const SizedBox(height: 16),
        SectionHeader(
          title: title,
          subtitle: message,
          compact: true,
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );
}
