import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class InlineMessage extends StatelessWidget {
  const InlineMessage(this.message, {super.key, this.isError = false});
  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Container(
          decoration: isError ? AppTheme.inlineErrorDecoration(context) : null,
          padding: isError ? AppTheme.cardPadding : EdgeInsets.zero,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                isError ? Icons.error_outline : Icons.info_outline,
                color: isError
                    ? theme.colorScheme.error
                    : theme.colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  message,
                  style: AppTheme.messageText(context, isError: isError),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
