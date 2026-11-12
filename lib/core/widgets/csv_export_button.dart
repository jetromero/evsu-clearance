import 'app_icon_button.dart';
import 'design_widgets.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'inline_message.dart';
import 'secondary_button.dart';
import '../theme/app_theme.dart';

/// The platform share sheet lets the user choose where to save/send the CSV.
class CsvExportButton extends StatefulWidget {
  const CsvExportButton({
    super.key,
    required this.filename,
    required this.load,
    this.iconOnly = false,
  });
  final String filename;
  final Future<String> Function() load;
  final bool iconOnly;

  @override
  State<CsvExportButton> createState() => _CsvExportButtonState();
}

class _CsvExportButtonState extends State<CsvExportButton> {
  bool _busy = false;
  String? _error;

  Future<void> _export() async {
    if (_busy) return;
    HapticFeedback.lightImpact();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final csv = await widget.load();
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(utf8.encode(csv), mimeType: 'text/csv')],
          fileNameOverrides: [widget.filename],
          sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
        ),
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
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) InlineMessage(_error!, isError: true),
            SecondaryButton(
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
