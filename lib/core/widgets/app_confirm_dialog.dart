import '../utils/app_haptics.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Dismissal (including Android back and tapping outside) means Cancel.
Future<bool> showAppConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => Dialog(
        constraints:
            MediaQuery.sizeOf(context).width >= AppTheme.expandedBreakpoint
            ? AppTheme.modalConstraints
            : null,
        child: Padding(
          padding: AppTheme.dialogPadding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: AppTheme.dialogTitle),
              const SizedBox(height: 12),
              Text(message, style: AppTheme.dialogMessage),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: AppTheme.cancelButtonStyle,
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      style: destructive
                          ? AppTheme.destructiveButtonStyle
                          : null,
                      onPressed: () {
                        AppHaptics.lightImpact();
                        Navigator.pop(context, true);
                      },
                      child: Text(confirmLabel),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ) ??
    false;
