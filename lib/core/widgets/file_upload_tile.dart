import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'app_icon_button.dart';

/// Shared upload target. Progress stays indeterminate until the server confirms.
class FileUploadTile extends StatelessWidget {
  const FileUploadTile({
    super.key,
    required this.onAdd,
    this.busy = false,
    this.fileName,
  });
  final VoidCallback? onAdd;
  final bool busy;
  final String? fileName;
  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: _UploadBorder(),
    child: Padding(
      padding: AppTheme.cardPadding,
      child: Column(
        children: [
          Row(
            children: [
              AppIconButton(
                icon: const Icon(Icons.upload_file_outlined),
                tooltip: 'Add photo or PDF',
                onPressed: busy ? null : onAdd,
              ),
              Expanded(
                child: TextButton(
                  onPressed: busy ? null : onAdd,
                  child: Text(
                    busy
                        ? 'Uploading ${fileName ?? 'proof'}...'
                        : 'Add photo or PDF',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
          Text('JPG, PNG or PDF, up to 5 MB', style: AppTheme.requestTerm),
          if (busy)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: LinearProgressIndicator(minHeight: 2),
            ),
        ],
      ),
    ),
  );
}

class _UploadBorder extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          const Radius.circular(AppTheme.inputRadius),
        ),
      );
    final paint = Paint()
      ..color = AppTheme.inputBorderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final metric in path.computeMetrics()) {
      for (double offset = 0; offset < metric.length; offset += 8) {
        canvas.drawPath(metric.extractPath(offset, offset + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
