import 'package:evsu_clearance/core/browser/in_app_browser.dart';
import 'package:evsu_clearance/core/theme/app_theme.dart';
import 'package:evsu_clearance/core/widgets/in_app_browser_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Recognizes named embedded browsers and Android/iOS WebViews', () {
    for (final marker in [
      'FBAN/Messenger',
      'FBAV/123',
      'Instagram 123',
      'TikTok',
      'BytedanceWebview',
      'Line/13',
      'Viber/19',
      'Android; wv) AppleWebKit/537.36',
      'MicroMessenger',
      'iPhone AppleWebKit/605.1.15 Mobile/15E148',
    ]) {
      expect(isInAppBrowser(marker), isTrue, reason: marker);
    }
    for (final ua in [
      'Mozilla/5.0 Chrome/123 Safari/537.36',
      'iPhone AppleWebKit/605 Version/17 Mobile/15 Safari/604',
      'iPhone AppleWebKit/605 CriOS/123 Mobile/15',
      'iPad AppleWebKit/605 FxiOS/120 Mobile/15',
      '',
    ]) {
      expect(isInAppBrowser(ua), isFalse, reason: ua);
    }
  });

  testWidgets(
    'Advice copies link, dismisses and leaves routed content usable',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      var taps = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [inAppBrowserDetectedProvider.overrideWithValue(true)],
          child: MaterialApp(
            theme: AppTheme.light,
            builder: (_, child) => InAppBrowserBanner(child: child!),
            home: Scaffold(
              body: TextButton(
                onPressed: () => taps++,
                child: const Text('Page action'),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Tap the menu, then Open in browser'), findsOneWidget);
      await tester.tap(find.text('Copy link'));
      await tester.pump();
      expect(copied, isNotNull);
      expect(find.text('Copied'), findsOneWidget);
      await tester.tap(find.text('Page action'));
      expect(taps, 1);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      expect(find.text('Tap the menu, then Open in browser'), findsNothing);
      expect(find.text('Page action'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Ordinary browsers and native app have no advice', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light,
          home: const InAppBrowserBanner(child: Scaffold(body: Text('Page'))),
        ),
      ),
    );
    expect(find.text('Copy link'), findsNothing);
    expect(find.text('Page'), findsOneWidget);
  });
}
