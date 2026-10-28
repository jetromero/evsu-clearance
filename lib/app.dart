import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'admin/presentation/admin_home_screen.dart';
import 'admin/presentation/create_staff_screen.dart';
import 'auth/application/auth_controller.dart';
import 'auth/presentation/access_screen.dart';
import 'auth/presentation/change_password_screen.dart';
import 'auth/presentation/login_screen.dart';
import 'core/presentation/home_screen.dart';
import 'core/theme/app_theme.dart';
import 'registrar/presentation/registrar_home_screen.dart';
import 'staff/presentation/staff_home_screen.dart';

class ClearanceApp extends ConsumerStatefulWidget {
  const ClearanceApp({super.key, this.setupMessage});

  final String? setupMessage;

  @override
  ConsumerState<ClearanceApp> createState() => _ClearanceAppState();
}

class _ClearanceAppState extends ConsumerState<ClearanceApp>
    with WidgetsBindingObserver {
  late final ProviderSubscription<AccessState> _authSubscription;
  late final GoRouter _router = GoRouter(
    redirect: (context, state) =>
        accessRedirect(ref.read(authControllerProvider), state.uri.path),
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) =>
            HomeScreen(setupMessage: widget.setupMessage),
      ),
      GoRoute(
        path: '/auth/login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/auth/check',
        builder: (context, state) => const AccessScreen(loading: true),
      ),
      GoRoute(
        path: '/auth/blocked',
        builder: (context, state) => const AccessScreen(),
      ),
      GoRoute(
        path: '/auth/change-password',
        builder: (context, state) => const ChangePasswordScreen(),
      ),
      GoRoute(
        path: '/staff',
        builder: (context, state) => const StaffHomeScreen(),
      ),
      GoRoute(
        path: '/registrar',
        builder: (context, state) => const RegistrarHomeScreen(),
      ),
      GoRoute(
        path: '/admin',
        builder: (context, state) => const AdminHomeScreen(),
      ),
      GoRoute(
        path: '/admin/create',
        builder: (context, state) => const CreateStaffScreen(),
      ),
    ],
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _authSubscription = ref.listenManual(
      authControllerProvider,
      (_, _) => _router.refresh(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(authControllerProvider.notifier).refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSubscription.close();
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'EVSU Ormoc Student Clearance',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light,
    routerConfig: _router,
  );
}
