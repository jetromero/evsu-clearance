import 'dart:js_interop';
import 'package:web/web.dart' as web;

Future<({String filename, String content})> captureDownload(
  Future<void> Function() action,
) async {
  String? filename, url;
  final listener = ((web.Event event) {
    final target = event.target;
    if (target != null && target.isA<web.HTMLAnchorElement>()) {
      final anchor = target as web.HTMLAnchorElement;
      if (anchor.download.isNotEmpty) {
        event.preventDefault();
        filename = anchor.download;
        url = anchor.href;
      }
    }
  }).toJS;
  web.document.addEventListener('click', listener);
  try {
    await action();
    if (url == null) throw StateError('No browser download was triggered');
    final response = await web.window.fetch(url!.toJS).toDart;
    return (
      filename: filename!,
      content: (await response.text().toDart).toDart,
    );
  } finally {
    web.document.removeEventListener('click', listener);
  }
}
