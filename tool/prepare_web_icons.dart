import 'dart:io';

import 'package:image/image.dart' as img;

/// Generate browser icons from the same supplied seal as the Android launcher.
void main() {
  final logo = img.decodePng(
    File('assets/images/evsu_logo.png').readAsBytesSync(),
  )!;
  for (final entry in {
    'favicon.png': (32, false),
    'icons/Icon-192.png': (192, false),
    'icons/Icon-512.png': (512, false),
    'icons/Icon-maskable-192.png': (192, true),
    'icons/Icon-maskable-512.png': (512, true),
  }.entries) {
    final (size, maskable) = entry.value;
    final canvas = img.Image(width: size, height: size, numChannels: 4);
    img.fill(canvas, color: img.ColorRgba8(250, 249, 245, 255));
    // Maskable icons need room around the seal for rounded launcher masks.
    final edge = (size * (maskable ? .66 : .9)).round();
    final scaled = img.copyResize(
      logo,
      width: logo.width >= logo.height ? edge : null,
      height: logo.height > logo.width ? edge : null,
      interpolation: img.Interpolation.average,
    );
    img.compositeImage(
      canvas,
      scaled,
      dstX: (size - scaled.width) ~/ 2,
      dstY: (size - scaled.height) ~/ 2,
    );
    File('web/${entry.key}').writeAsBytesSync(img.encodePng(canvas));
  }
  stdout.writeln('Prepared EVSU web icons.');
}
