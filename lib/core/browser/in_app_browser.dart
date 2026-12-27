/// Advisory UA detection only; never use this to make security decisions.
bool isInAppBrowser(String userAgent) {
  return RegExp(
        r'FBAN|FBAV|FB_IAB|Messenger|Instagram|TikTok|BytedanceWebview|'
        r'musical_ly|trill|Line/|Viber|MicroMessenger|Snapchat|Twitter|'
        r'LinkedInApp|Pinterest|\bwv\b|WebView',
        caseSensitive: false,
      ).hasMatch(userAgent) ||
      // iOS embedded WKWebViews typically omit Safari's version/product tokens.
      (RegExp(r'iPhone|iPad|iPod', caseSensitive: false).hasMatch(userAgent) &&
          userAgent.contains('AppleWebKit') &&
          !RegExp(
            r'Safari/|CriOS/|FxiOS/|EdgiOS/|OPiOS/',
            caseSensitive: false,
          ).hasMatch(userAgent));
}
