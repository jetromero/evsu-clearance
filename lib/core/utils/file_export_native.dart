import 'dart:typed_data';
import 'dart:ui';

import 'package:share_plus/share_plus.dart';

Future<void> exportFile({
  required Uint8List bytes,
  required String filename,
  required String mimeType,
  required Rect sharePositionOrigin,
}) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(bytes, mimeType: mimeType)],
      fileNameOverrides: [filename],
      sharePositionOrigin: sharePositionOrigin,
    ),
  );
}
