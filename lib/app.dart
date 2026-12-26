import 'admin/presentation/setup_management_screen.dart';
import 'requests/presentation/verify_qr_screen.dart';
import 'core/widgets/design_widgets.dart';
import 'auth/application/web_inactivity_guard.dart';
import 'profile/presentation/profile_screen.dart';
import 'profile/data/profile_photo_repository.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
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
import 'core/presentation/not_found_screen.dart';
import 'core/navigation/page_titles.dart';
import 'core/notifications/notification_service.dart';
import 'core/notifications/inbox.dart';
import 'core/notifications/notification_navigation.dart';
import 'core/notifications/notifications_screen.dart';
import 'core/utils/app_error.dart';
import 'dart:convert';
import 'core/theme/app_theme.dart';
import 'core/navigation/role_shell.dart';
import 'core/navigation/queue_counts.dart';
import 'auth/domain/staff_profile.dart';
import 'staff/presentation/staff_history_screen.dart';
import 'staff/data/staff_history_repository.dart';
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
import 'student/domain/student_clearance.dart';
import 'admin/presentation/request_setup_screen.dart';
import 'admin/presentation/reassign_position_screen.dart';
import 'student/presentation/request_clearance_screen.dart';
import 'requests/presentation/request_list_screen.dart';
import 'requests/presentation/request_detail_screen.dart';
import 'requests/data/request_list_repository.dart';

class ClearanceApp extends ConsumerStatefulWidget {
  const ClearanceApp({super.key, this.setupMessage, this.initialLocation});

  final String? setupMessage;
  final String? initialLocation;

  @override
  ConsumerState<ClearanceApp> createState() => _ClearanceAppState();
}

class _ClearanceAppState extends ConsumerState<ClearanceApp>
    with WidgetsBindingObserver {
  late final ProviderSubscription<AccessState> _authSubscription;
  StreamSubscription<Uri>? _linkSubscription;
  StreamSubscription<String>? _notificationSubscription,
      _notificationOpenSubscription;
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  Uri? _lastLink;
  final _rootNavigatorKey = GlobalKey<NavigatorState>();
  String? _restoringLocation;
  String _pageTitle = 'EVSU Clearance';

  String? _redirect(BuildContext context, GoRouterState state) {
    // Unknown URLs need the friendly error page, including when signed out.
    if (state.error != null) return null;
    final access = ref.read(authControllerProvider);
    if (access.status == AccessStatus.loading &&
        state.uri.path != '/auth/check') {
      // Auth callbacks are consumed separately; never copy their tokens here.
      _restoringLocation ??= state.uri.removeFragment().toString();
    } else if (access.status != AccessStatus.loading &&
        state.uri.path == '/auth/check' &&
        _restoringLocation != null) {
      final destination = _restoringLocation;
      _restoringLocation = null;
      return destination;
    }
    return accessRedirect(access, state.uri.path);
  }

  late final GoRouter _router = GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: widget.initialLocation ?? (kIsWeb ? null : '/'),
    overridePlatformDefaultLocation: widget.initialLocation != null || !kIsWeb,
    redirect: _redirect,
    errorBuilder: (context, state) => const NotFoundScreen(),
    routes: [
      GoRoute(
        path: '/admin/verify-qr',
        builder: (_, _) => const VerifyQrScreen(),
      ),
      GoRoute(
        path: '/registrar/verify-qr',
        builder: (_, _) => const VerifyQrScreen(),
      ),
      GoRoute(
        path: '/profile',
        builder: (context, state) => const ProfileScreen(),
      ),
      GoRoute(
        path: '/notifications',
        builder: (context, state) => const NotificationsScreen(),
      ),
      for (final role in ['admin', 'registrar'])
        GoRoute(
          path: '/$role/request-detail',
          builder: (context, state) => RequestDetailScreen(
            requestId: state.uri.queryParameters['id'],
            target: state.extra is RequestDetailTarget
                ? state.extra as RequestDetailTarget
                : null,
          ),
        ),
      GoRoute(
        path: '/requests',
        redirect: (context, state) =>
            '${ref.read(authControllerProvider).profile!.role.homePath}/requests',
      ),
      GoRoute(
        path: '/analytics',
        redirect: (context, state) =>
            '${ref.read(authControllerProvider).profile!.role.homePath}/analytics',
      ),
      GoRoute(
        path: '/staff/request/:id',
        builder: (context, state) =>
            StaffRequestScreen(requestId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/registrar/reject/:id',
        builder: (context, state) => RejectRequestScreen(
          requestId: state.pathParameters['id']!,
          status: state.uri.queryParameters['status'] ?? 'submitted',
          step: int.tryParse(state.uri.queryParameters['step'] ?? ''),
        ),
      ),
      GoRoute(
        path: '/student/resubmit',
        builder: (context, state) => state.extra is StudentResubmission
            ? RequestClearanceScreen(
                resubmission: state.extra as StudentResubmission,
              )
            : const CheckStatusScreen(),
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
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) =>
            RoleShell(role: StaffRole.admin, navigationShell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/admin',
                builder: (context, state) => const AdminHomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/admin/requests',
                builder: (context, state) =>
                    const RequestListScreen(isRoleTab: true),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/admin/analytics',
                builder: (context, state) =>
                    const AnalyticsScreen(isRoleTab: true),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/admin/reassign',
                builder: (context, state) => const RequestSetupScreen(),
                routes: [
                  for (final section in [
                    'delegations',
                    'hold_types',
                    'domains',
                    'settings',
                  ])
                    GoRoute(
                      path: section,
                      builder: (_, _) =>
                          SetupManagementScreen(section: section),
                    ),
                  GoRoute(
                    path: 'positions',
                    builder: (context, state) => const ReassignPositionScreen(),
                  ),
                  GoRoute(
                    path: 'document_types',
                    builder: (context, state) => const RequestSetupEditor(
                      title: 'Document types',
                      table: 'document_types',
                    ),
                  ),
                  GoRoute(
                    path: 'clearance_purposes',
                    builder: (context, state) => const RequestSetupEditor(
                      title: 'Purposes',
                      table: 'clearance_purposes',
                    ),
                  ),
                  GoRoute(
                    path: 'consent',
                    builder: (context, state) => const RequestSetupEditor(
                      title: 'Terms and privacy text',
                      table: 'consent',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) =>
            RoleShell(role: StaffRole.registrar, navigationShell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/registrar',
                builder: (context, state) => const RegistrarHomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/registrar/final',
                builder: (context, state) =>
                    const FinalConfirmationScreen(isRoleTab: true),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/registrar/requests',
                builder: (context, state) =>
                    const RequestListScreen(isRoleTab: true),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/registrar/analytics',
                builder: (context, state) =>
                    const AnalyticsScreen(isRoleTab: true),
              ),
            ],
          ),
        ],
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) =>
            RoleShell(role: StaffRole.staff, navigationShell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/staff',
                builder: (context, state) => const StaffHomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/staff/history',
                builder: (context, state) => const StaffHistoryScreen(),
              ),
            ],
          ),
        ],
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
    final notifications = NotificationService.instance;
    _notificationSubscription = notifications.messages.listen((title) {
      _messenger.currentState?.showSnackBar(AppSnackbar(content: Text(title)));
    });
    _notificationOpenSubscription = ref
        .read(notificationOpensProvider)
        .listen(_openNotification);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final kind = notifications.initialKind;
      notifications.initialKind = null;
      if (kind != null) _openNotification(kind);
      unawaited(notifications.refreshRegistration());
    });
    _authSubscription = ref.listenManual(authControllerProvider, (
      previous,
      next,
    ) {
      if (next.status == AccessStatus.signedOut &&
          previous?.status != AccessStatus.signedOut) {
        ref.invalidate(inboxProvider);
        ref.invalidate(profilePhotoUrlProvider);
        _pendingNotification = null;
        ref.invalidate(staffPageProvider);
        ref.invalidate(accountOptionsProvider);
        ref.invalidate(reassignmentStaffProvider);
        ref.invalidate(registrarQueueProvider);
        ref.invalidate(registrarRequestProvider);
        ref.invalidate(registrarFinalQueueProvider);
        ref.invalidate(pendingRequestsProvider);
        ref.invalidate(staffRequestProvider);
        ref.invalidate(analyticsTermsProvider);
        ref.invalidate(analyticsDataProvider);
        ref.invalidate(requestListProvider);
        ref.invalidate(verifyCountProvider);
        ref.invalidate(confirmCountProvider);
        ref.invalidate(pendingCountProvider);
        ref.invalidate(staffHistoryProvider);
        ref.invalidate(doneTodayProvider);
      }
      _router.refresh();
      if (next.status == AccessStatus.ready &&
          !next.isRecovery &&
          next.profile?.mustChangePassword == false &&
          _pendingNotification != null) {
        final pending = _pendingNotification!;
        _pendingNotification = null;
        unawaited(_openNotification(pending));
      }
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
    if (kIsWeb) {
      _router.routerDelegate.addListener(_updatePageTitle);
      _updatePageTitle();
    }
  }

  void _updatePageTitle() {
    // Redirects may notify during build; update Flutter's Title after the frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final title = pageTitleForPath(
        _router.routerDelegate.currentConfiguration.uri.path,
      );
      if (title != _pageTitle) setState(() => _pageTitle = title);
    });
  }

  void _receiveLink(Uri uri) {
    if (!mounted ||
        !isPasswordResetLink(uri) ||
        !hasAuthCallback(uri) ||
        uri == _lastLink) {
      return;
    }
    _lastLink = uri;
    ref.read(authControllerProvider.notifier).handleRecoveryLink(uri);
  }

  String? _pendingNotification;
  Future<void> _openNotification(String kind) async {
    if (!mounted) return;
    final state = ref.read(authControllerProvider);
    if (state.status == AccessStatus.loading) {
      _pendingNotification = kind;
      return;
    }
    Map<String, dynamic> data = {};
    try {
      data = Map<String, dynamic>.from(jsonDecode(kind) as Map);
    } catch (_) {
      data = {'kind': kind};
    }
    final id = data['in_app_notification_id'];
    if (state.status != AccessStatus.ready) {
      if (id is String && id.isNotEmpty) {
        _pendingNotification = kind;
        _router.go('/auth/login');
      } else {
        _router.go(
          data['kind'] == 'request_status' ? '/student/status' : '/auth/login',
        );
      }
      return;
    }
    final owner = ref.read(inboxOwnerProvider);
    if (owner == null) {
      _pendingNotification = kind;
      return;
    }
    if (id is String && id.isNotEmpty) {
      InboxItem? item;
      try {
        item = await ref.read(inboxLookupProvider)(id);
      } catch (_) {
        /* Inbox offers refresh/retry when offline. */
      }
      if (!mounted || owner != ref.read(inboxOwnerProvider)) return;
      if (item != null) {
        final markRead = ref.read(inboxReadActionProvider);
        openInboxDestination(_router, state.profile!.role, item);
        await WidgetsBinding.instance.endOfFrame;
        try {
          await markRead(id);
        } catch (error) {
          _messenger.currentState?.showSnackBar(
            AppSnackbar(content: Text(userMessage(error))),
          );
        }
        return;
      }
    }
    if (mounted) _router.push('/notifications');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(authControllerProvider.notifier).refresh();
      unawaited(NotificationService.instance.refreshRegistration());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSubscription.close();
    _linkSubscription?.cancel();
    _notificationSubscription?.cancel();
    _notificationOpenSubscription?.cancel();
    if (kIsWeb) _router.routerDelegate.removeListener(_updatePageTitle);
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: _pageTitle,
    scaffoldMessengerKey: _messenger,
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light,
    themeMode: ThemeMode.light,
    routerConfig: _router,
    builder: (context, child) =>
        WebInactivityGuard(child: child ?? const SizedBox.shrink()),
  );
}
