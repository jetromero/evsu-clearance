import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui';

import 'package:web/web.dart' as web;

/// Download locally, including browsers that implement the Web Share API.
Future<void> exportFile({
  required Uint8List bytes,
  required String filename,
  required String mimeType,
  required Rect sharePositionOrigin,
}) async {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = filename
    ..style.display = 'none';
  try {
    web.document.body!.appendChild(anchor);
    anchor.click();
  } finally {
    anchor.remove();
    // Allow Chrome to consume the Blob before freeing it. Nothing is uploaded.
    Timer(const Duration(seconds: 60), () => web.URL.revokeObjectURL(url));
  }
}
