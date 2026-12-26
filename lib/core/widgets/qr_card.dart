import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../theme/app_theme.dart';
import '../utils/file_export.dart';
import '../../student/domain/student_clearance.dart';
import 'design_widgets.dart';
import 'secondary_button.dart';
import 'inline_message.dart';
import 'reference_code_row.dart';

class QrCard extends StatefulWidget {
  const QrCard({super.key, required this.reference, this.completedAt});
  final String reference;
  final String? completedAt;
  @override
  State<QrCard> createState() => _QrCardState();
}

class _QrCardState extends State<QrCard> {
  bool _busy = false;
  String? _error;
  Future<void> _download() async {
    final box = context.findRenderObject() as RenderBox;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final painter = QrPainter(
        data: widget.reference,
        version: QrVersions.auto,
        eyeStyle: const QrEyeStyle(color: AppTheme.text),
        dataModuleStyle: const QrDataModuleStyle(color: AppTheme.text),
      );
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawColor(AppTheme.canvas, BlendMode.src);
      canvas.translate(32, 32);
      painter.paint(canvas, const Size(448, 448));
      final picture = recorder.endRecording();
      final image = await picture.toImage(512, 512);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      await exportFile(
        bytes: bytes!.buffer.asUint8List(),
        filename: '${widget.reference}.png',
        mimeType: 'image/png',
        sharePositionOrigin: origin,
      );
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not download QR. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => DarkCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Clearance completed', style: AppTheme.darkTitle),
        const SizedBox(height: 12),
        ReferenceCodeRow(code: widget.reference, dark: true),
        Text(
          'Completion date: ${displayDate(widget.completedAt)}',
          style: AppTheme.darkCaption,
        ),
        const SizedBox(height: 16),
        Center(
          child: ClipRRect(
            borderRadius: AppTheme.qrRadius,
            child: QrImageView(
              data: widget.reference,
              size: 180,
              backgroundColor: AppTheme.canvas,
              eyeStyle: const QrEyeStyle(color: AppTheme.text),
              dataModuleStyle: const QrDataModuleStyle(color: AppTheme.text),
              semanticsLabel: 'Clearance QR reference ${widget.reference}',
            ),
          ),
        ),
        const SizedBox(height: 16),
        SecondaryButton(
          label: _busy ? 'Preparing QR...' : 'Download QR',
          onPressed: _busy ? null : _download,
        ),
        const SizedBox(height: 8),
        Text(
          'Not transferable. Do not share this QR.',
          style: AppTheme.darkCaption,
        ),
        if (_error != null) InlineMessage(_error!, isError: true),
      ],
    ),
  );
}
