import 'dart:io';

/// Flutter 3.35's Windows browser-test server misidentifies CanvasKit paths.
/// Serving the SDK's own files as test assets avoids editing the Flutter SDK.
/// These generated assets are ignored by Git and never bundled with the app.
void main() {
  final cache = File(Platform.resolvedExecutable).parent.parent.parent;
  final source = Directory('${cache.path}/flutter_web_sdk/canvaskit');
  if (!source.existsSync()) {
    stderr.writeln(
      'Run flutter precache --web first, using the Flutter SDK Dart.',
    );
    exitCode = 1;
    return;
  }
  for (final file in source.listSync(recursive: true).whereType<File>()) {
    if (!file.path.endsWith('.js') && !file.path.endsWith('.wasm')) continue;
    final relative = file.path.substring(source.path.length + 1);
    final destination = File('test/canvaskit/$relative');
    destination.parent.createSync(recursive: true);
    file.copySync(destination.path);
  }
  stdout.writeln('Prepared local CanvasKit for Chrome tests.');
}
