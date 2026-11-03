import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/config/supabase_config.dart';
import 'core/notifications/notification_service.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/session_loading_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: _AppStartup()));
}

/// Paint the splash before waiting for Supabase to restore the stored session.
class _AppStartup extends StatefulWidget {
  const _AppStartup();
  @override
  State<_AppStartup> createState() => _AppStartupState();
}

class _AppStartupState extends State<_AppStartup> {
  late final _initialization = _initialize();

  Future<String?> _initialize() async {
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
          home: const SessionLoadingScreen(),
        );
      }
      return ClearanceApp(setupMessage: snapshot.data);
    },
  );
}
