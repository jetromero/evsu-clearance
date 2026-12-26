import 'core/widgets/responsive_layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:go_router/go_router.dart';

import 'app.dart';
import 'auth/data/recovery_link_source.dart';
import 'auth/domain/recovery_links.dart';
import 'core/config/supabase_config.dart';
import 'core/notifications/notification_service.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/session_loading_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // The SDK supplies a native no-op, so Android keeps its existing navigation.
  usePathUrlStrategy();
  if (kIsWeb) GoRouter.optionURLReflectsImperativeAPIs = true;
  // Capture the address before the splash/router can replace an Auth callback
  // or a deep link. The callback stays in memory and is consumed only once.
  final launchUri = kIsWeb ? Uri.base : null;
  runApp(
    ProviderScope(
      overrides: [
        if (launchUri != null)
          recoveryLinkSourceProvider.overrideWithValue(
            BrowserRecoveryLinks(launchUri),
          ),
      ],
      child: _AppStartup(launchUri: launchUri),
    ),
  );
}

/// Paint the splash before waiting for Supabase to restore the stored session.
class _AppStartup extends StatefulWidget {
  const _AppStartup({this.launchUri});
  final Uri? launchUri;
  @override
  State<_AppStartup> createState() => _AppStartupState();
}

class _AppStartupState extends State<_AppStartup> {
  late final _initialization = _initialize();

  Future<String?> _initialize() async {
    await RailPreferences.load();
    if (mounted) {
      await precacheImage(
        const AssetImage('assets/images/evsu_logo.png'),
        context,
      );
    }
    final message = await SupabaseConfig.initialize();
    await NotificationService.instance.initialize(SupabaseConfig.client);
    return message;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _initialization,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return MaterialApp(
          title: 'EVSU Clearance',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          home: kIsWeb ? null : const SessionLoadingScreen(),
          // A temporary Navigator would report "/" to the browser while the
          // real nested URL is loading, corrupting Back/Forward history.
          builder: kIsWeb
              ? (context, child) => const SessionLoadingScreen()
              : null,
        );
      }
      return ClearanceApp(
        setupMessage: snapshot.data,
        // Auth callback query/fragment may contain tokens. The link source owns
        // those; only the page path is needed for browser routing.
        initialLocation: widget.launchUri == null
            ? null
            : (isPasswordResetLink(widget.launchUri!)
                  ? '/auth/reset-password'
                  : Uri(
                      path: widget.launchUri!.path,
                      query: widget.launchUri!.hasQuery
                          ? widget.launchUri!.query
                          : null,
                    ).toString()),
      );
    },
  );
}
