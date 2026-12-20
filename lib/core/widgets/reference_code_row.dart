import '../utils/app_haptics.dart';
import 'app_icon_button.dart';
import 'design_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// Display the database value verbatim: both short and legacy codes stay usable.
class ReferenceCodeRow extends StatelessWidget {
  const ReferenceCodeRow({super.key, required this.code, this.dark = false});
  final String code;
  final bool dark;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: SelectableText(
          code,
          style: dark ? AppTheme.darkCode : AppTheme.referenceCode,
        ),
      ),
      AppIconButton(
        tooltip: 'Copy reference code',
        foregroundColor: dark ? AppTheme.onDark : null,
        icon: const Icon(Icons.copy_outlined),
        onPressed: () async {
          AppHaptics.lightImpact();
          try {
            await Clipboard.setData(ClipboardData(text: code));
            if (!context.mounted) return;
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const AppSnackbar(content: Text('Copied')));
          } catch (_) {
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const AppSnackbar(
                content: Text('Could not copy. Please try again.'),
              ),
            );
          }
        },
      ),
    ],
  );
}
