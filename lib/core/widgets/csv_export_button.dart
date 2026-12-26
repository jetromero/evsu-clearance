import '../utils/app_haptics.dart';
import 'app_icon_button.dart';
import 'design_widgets.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import '../utils/file_export.dart';

import 'inline_message.dart';
import 'secondary_button.dart';
import '../theme/app_theme.dart';

/// Download CSV in a browser; keep the existing share sheet on mobile.
class CsvExportButton extends StatefulWidget {
  const CsvExportButton({
    super.key,
    required this.filename,
    required this.load,
    this.iconOnly = false,
    this.compact = false,
  });
  final String filename;
  final Future<String> Function() load;
  final bool iconOnly;
  final bool compact;

  @override
  State<CsvExportButton> createState() => _CsvExportButtonState();
}

class _CsvExportButtonState extends State<CsvExportButton> {
  bool _busy = false;
  String? _error;

  Future<void> _export() async {
    if (_busy) return;
    AppHaptics.lightImpact();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final csv = await widget.load();
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox;
      await exportFile(
        bytes: utf8.encode(csv),
        filename: widget.filename,
        mimeType: 'text/csv',
        sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
      );
    } catch (_) {
      if (mounted) {
        if (widget.iconOnly) {
          ScaffoldMessenger.of(context).showSnackBar(
            const AppSnackbar(
              content: Text(
                'Could not export the CSV. Check your connection and retry.',
              ),
            ),
          );
        }
        setState(
          () => _error =
              'Could not export the CSV. Check your connection and tap Retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => widget.iconOnly
      ? AppIconButton(
          tooltip: _busy
              ? 'Exporting...'
              : _error != null
              ? 'Retry CSV export'
              : 'Export CSV',
          onPressed: _busy ? null : _export,
          icon: _busy
              ? const SizedBox.square(
                  dimension: AppTheme.buttonIconSize,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(
                  _error != null ? Icons.refresh : Icons.file_download_outlined,
                ),
        )
      : Column(
          crossAxisAlignment: widget.compact
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.stretch,
          children: [
            if (_error != null) InlineMessage(_error!, isError: true),
            SecondaryButton(
              fullWidth: !widget.compact,
              label: _busy
                  ? 'Exporting...'
                  : _error != null
                  ? 'Retry CSV export'
                  : 'Export CSV',
              icon: Icons.file_download_outlined,
              isLoading: _busy,
              onPressed: _busy ? null : _export,
            ),
          ],
        );
}
