import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// Display the database value verbatim: both short and legacy codes stay usable.
class ReferenceCodeRow extends StatelessWidget {
  const ReferenceCodeRow({super.key, required this.code});
  final String code;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: SelectableText(code, style: AppTheme.referenceCode)),
      IconButton(
        tooltip: 'Copy reference code',
        icon: const Icon(Icons.copy_outlined),
        onPressed: () async {
          HapticFeedback.lightImpact();
          try {
            await Clipboard.setData(ClipboardData(text: code));
            if (!context.mounted) return;
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('Copied')));
          } catch (_) {
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Could not copy. Please try again.'),
              ),
            );
          }
        },
      ),
    ],
  );
}
