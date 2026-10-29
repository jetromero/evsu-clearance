import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/offline_provider.dart';
import '../theme/app_theme.dart';

/// Re-check on resume because Android suspends connection events in background.
class OfflineBanner extends ConsumerStatefulWidget {
  const OfflineBanner({super.key});
  @override
  ConsumerState<OfflineBanner> createState() => _OfflineBannerState();
}

class _OfflineBannerState extends ConsumerState<OfflineBanner>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.invalidate(offlineProvider);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final offline = ref.watch(offlineProvider).asData?.value ?? false;
    if (!offline) return const SizedBox.shrink();
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: AppTheme.screenPadding,
        child: Container(
          decoration: AppTheme.remarksDecoration,
          padding: AppTheme.remarksPadding,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.wifi_off_outlined),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  "You're offline. Connect to the internet to check for updates.",
                  style: AppTheme.requestProgram,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
