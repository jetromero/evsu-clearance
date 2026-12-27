// Keep browser APIs out of Android builds, and native sharing out of web exports.
export 'file_export_native.dart'
    if (dart.library.js_interop) 'file_export_web.dart';
