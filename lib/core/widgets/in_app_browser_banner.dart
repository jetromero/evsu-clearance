import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../browser/browser_environment.dart';
import '../browser/in_app_browser.dart';
import '../theme/app_theme.dart';
import 'design_widgets.dart';

final inAppBrowserDetectedProvider = Provider<bool>(
  (_) => kIsWeb && isInAppBrowser(browserUserAgent),
);

/// Outside the router so advice and its dismissal persist across every route.
class InAppBrowserBanner extends ConsumerStatefulWidget {
  const InAppBrowserBanner({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<InAppBrowserBanner> createState() => _InAppBrowserBannerState();
}

class _InAppBrowserBannerState extends ConsumerState<InAppBrowserBanner> {
  late bool _dismissed = browserBannerDismissed;
  bool _copying = false;
  String _copyLabel = 'Copy link';

  Future<void> _copy() async {
    setState(() => _copying = true);
    try {
      // Auth callback credentials must never be copied into another browser.
      final uri = Uri.base;
      final query = Map<String, dynamic>.from(uri.queryParametersAll)
        ..removeWhere(
          (key, _) => const {
            'code',
            'access_token',
            'refresh_token',
            'token',
            'token_hash',
          }.contains(key),
        );
      await Clipboard.setData(
        ClipboardData(
          text: uri.replace(queryParameters: query, fragment: '').toString(),
        ),
      );
      if (mounted) setState(() => _copyLabel = 'Copied');
    } catch (_) {
      if (mounted) setState(() => _copyLabel = 'Try copying again');
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(inAppBrowserDetectedProvider)) {
      return widget.child;
    }
    return Column(
      children: [
        if (!_dismissed)
          Material(
            color: AppTheme.canvas,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: SummaryCard(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'For the best experience, open this page in Chrome or Safari.',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Tap the menu, then Open in browser',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            AppTextButton(
                              onPressed: _copying ? null : _copy,
                              child: Text(_copyLabel),
                            ),
                          ],
                        ),
                      ),
                      // This banner is above the root Navigator/Overlay. Use a
                      // semantic label instead of an Overlay-dependent tooltip.
                      Semantics(
                        label: 'Dismiss browser advice',
                        button: true,
                        child: IconButton(
                          style: AppTheme.plainIconButtonStyle(),
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            dismissBrowserBanner();
                            setState(() => _dismissed = true);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        Expanded(
          key: const ValueKey('browser-banner-content'),
          child: widget.child,
        ),
      ],
    );
  }
}
