import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'admin/presentation/admin_home_screen.dart';
import 'admin/presentation/create_staff_screen.dart';
import 'analytics/data/analytics_repository.dart';
import 'analytics/presentation/analytics_screen.dart';
import 'auth/application/auth_controller.dart';
import 'auth/data/recovery_link_source.dart';
import 'auth/domain/recovery_links.dart';
import 'auth/presentation/access_screen.dart';
import 'auth/presentation/change_password_screen.dart';
import 'auth/presentation/forgot_password_screen.dart';
import 'auth/presentation/login_screen.dart';
import 'auth/presentation/reset_password_screen.dart';
import 'core/presentation/home_screen.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/session_loading_screen.dart';
import 'admin/data/admin_repository.dart';
import 'registrar/presentation/registrar_home_screen.dart';
import 'registrar/presentation/final_confirmation_screen.dart';
import 'registrar/presentation/reject_request_screen.dart';
import 'registrar/data/registrar_repository.dart';
import 'staff/presentation/staff_home_screen.dart';
import 'staff/presentation/staff_request_screen.dart';
import 'staff/data/staff_repository.dart';
import 'student/presentation/check_status_screen.dart';
import 'student/presentation/request_clearance_screen.dart';

class ClearanceApp extends ConsumerStatefulWidget {
  const ClearanceApp({super.key, this.setupMessage});

  final String? setupMessage;

  @override
  ConsumerState<ClearanceApp> createState() => _ClearanceAppState();
}

class _ClearanceAppState extends ConsumerState<ClearanceApp>
    with WidgetsBindingObserver {
  late final ProviderSubscription<AccessState> _authSubscription;
  StreamSubscription<Uri>? _linkSubscription;
  Uri? _lastLink;
  late final GoRouter _router = GoRouter(
    initialLocation: '/',
    overridePlatformDefaultLocation: true,
    redirect: (context, state) =>
        accessRedirect(ref.read(authControllerProvider), state.uri.path),
    routes: [
      GoRoute(
        path: '/analytics',
        builder: (context, state) => const AnalyticsScreen(),
      ),
      GoRoute(
        path: '/registrar/final',
        builder: (context, state) => const FinalConfirmationScreen(),
      ),
      GoRoute(
        path: '/staff/request/:id',
        builder: (context, state) =>
            StaffRequestScreen(requestId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/registrar/reject/:id',
        builder: (context, state) =>
            RejectRequestScreen(requestId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/student/request',
        builder: (context, state) => const RequestClearanceScreen(),
      ),
      GoRoute(
        path: '/student/status',
        builder: (context, state) => const CheckStatusScreen(),
      ),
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
        path: '/auth/forgot-password',
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/auth/reset-password',
        builder: (context, state) => const ResetPasswordScreen(),
      ),
      GoRoute(
        path: '/auth/check',
        builder: (context, state) => const SessionLoadingScreen(),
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
    _authSubscription = ref.listenManual(authControllerProvider, (
      previous,
      next,
    ) {
      if (next.status == AccessStatus.signedOut &&
          previous?.status != AccessStatus.signedOut) {
        ref.invalidate(staffPageProvider);
        ref.invalidate(accountOptionsProvider);
        ref.invalidate(registrarQueueProvider);
        ref.invalidate(registrarRequestProvider);
        ref.invalidate(registrarFinalQueueProvider);
        ref.invalidate(pendingRequestsProvider);
        ref.invalidate(staffRequestProvider);
        ref.invalidate(analyticsTermsProvider);
        ref.invalidate(analyticsDataProvider);
      }
      _router.refresh();
    });
    final links = ref.read(recoveryLinkSourceProvider);
    _linkSubscription = links.links.listen(
      _receiveLink,
      onError: (Object _) {},
    );
    // A cold start may also appear in the stream. Consume each URL only once.
    links
        .initialLink()
        .then((uri) {
          if (uri != null) _receiveLink(uri);
        })
        .catchError((Object _) {
          /* No raw link or token is logged. */
        });
  }

  void _receiveLink(Uri uri) {
    if (!mounted || !isPasswordResetLink(uri) || uri == _lastLink) return;
    _lastLink = uri;
    ref.read(authControllerProvider.notifier).handleRecoveryLink(uri);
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
    _linkSubscription?.cancel();
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'EVSU Ormoc Student Clearance',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light,
    themeMode: ThemeMode.light,
    routerConfig: _router,
  );
}
