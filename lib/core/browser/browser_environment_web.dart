import 'package:web/web.dart' as web;

const _dismissalKey = 'evsu.inAppBrowserBanner.dismissed';
String get browserUserAgent => web.window.navigator.userAgent;
bool get browserBannerDismissed {
  try {
    return web.window.sessionStorage.getItem(_dismissalKey) == '1';
  } catch (_) {
    // Some embedded browsers disable Storage. Widget state still remembers it.
    return false;
  }
}

void dismissBrowserBanner() {
  try {
    web.window.sessionStorage.setItem(_dismissalKey, '1');
  } catch (_) {
    // This advice must never block the app when browser Storage is unavailable.
  }
}
