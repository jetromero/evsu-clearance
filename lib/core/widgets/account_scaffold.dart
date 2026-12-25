import 'responsive_layout.dart';
import 'app_icon_button.dart';
import 'design_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../auth/application/auth_controller.dart';
import '../theme/app_theme.dart';
import '../utils/app_error.dart';
import 'app_confirm_dialog.dart';
import 'offline_banner.dart';
import '../notifications/notifications_screen.dart';
import '../../profile/presentation/staff_photo_avatar.dart';

class AccountScaffold extends ConsumerStatefulWidget {
  const AccountScaffold({
    super.key,
    required this.title,
    required this.child,
    this.showSignOut = true,
    this.actions = const [],
    this.alwaysShowBack = false,
    this.backFallback = '/',
    this.hasUnsavedChanges,
    this.busy = false,
    this.isRoleTab = false,
    this.floatingActionButton,
    this.bottomBar,
    this.showTitle = true,
    this.embedded = false,
  });
  final bool embedded;
  final String title;
  final bool showTitle;
  final Widget child;
  final bool showSignOut;
  final List<Widget> actions;
  final bool alwaysShowBack;
  final String backFallback;
  final bool Function()? hasUnsavedChanges;
  final bool busy;
  final bool isRoleTab;
  final Widget? floatingActionButton;
  final Widget? bottomBar;

  @override
  ConsumerState<AccountScaffold> createState() => _AccountScaffoldState();
}

class _AccountScaffoldState extends ConsumerState<AccountScaffold> {
  bool _allowPop = false;
  bool _asking = false;
  bool _loggingOut = false;

  Future<void> _showAccount() async {
    if (_asking || _loggingOut || widget.busy) return;
    _asking = true;
    final profile = ref.read(authControllerProvider).profile;
    final logout = await showAppBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        top: false,
        child: Padding(
          padding: AppTheme.screenPadding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                profile?.fullName ?? 'Staff account',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(
                profile?.role.label ?? 'Staff',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 24),
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: const Text('Profile'),
                onTap: () => Navigator.of(context).pop(false),
              ),
              ListTile(
                leading: const Icon(Icons.logout),
                title: const Text('Log out'),
                onTap: () => Navigator.of(context).pop(true),
              ),
            ],
          ),
        ),
      ),
    );
    _asking = false;
    if (mounted && logout == false) await context.push('/profile');
    if (mounted && logout == true) await _logout();
  }

  Future<void> _back() async {
    if (widget.busy || _asking || _loggingOut) return;
    _asking = true;
    final dirty = widget.hasUnsavedChanges?.call() ?? false;
    final accepted =
        !dirty ||
        await showAppConfirmDialog(
          context,
          title: 'Discard changes?',
          message: 'Your unsaved input will be lost.',
          confirmLabel: 'Discard',
          destructive: true,
        );
    _asking = false;
    if (!mounted || !accepted) return;
    final router = GoRouter.of(context);
    if (router.canPop()) {
      // Allow this confirmed pop through both Flutter and Android back handling.
      setState(() => _allowPop = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) router.pop();
      });
    } else {
      router.go(widget.backFallback);
    }
  }

  Future<void> _logout() async {
    if (_loggingOut || _asking || widget.busy) return;
    _asking = true;
    final accepted = await showAppConfirmDialog(
      context,
      title: 'Log out',
      message: 'Are you sure you want to log out?',
      confirmLabel: 'Log out',
      destructive: true,
    );
    _asking = false;
    if (!mounted || !accepted) return;
    _loggingOut = true;
    final navigator = Navigator.of(context, rootNavigator: true);
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    // Keep the dialog route reference so redirects cannot dismiss another route.
    final loader = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: Dialog(
          child: Padding(
            padding: AppTheme.dialogPadding,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 16),
                Text('Signing out...', style: AppTheme.dialogMessage),
              ],
            ),
          ),
        ),
      ),
    );
    navigator.push(loader);
    try {
      await ref.read(authControllerProvider.notifier).signOut();
      if (loader.isActive) navigator.removeRoute(loader);
      router.go('/');
    } catch (error) {
      if (loader.isActive) navigator.removeRoute(loader);
      messenger.showSnackBar(AppSnackbar(content: Text(userMessage(error))));
    } finally {
      _loggingOut = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final showBack =
        !widget.embedded &&
        !widget.isRoleTab &&
        (widget.alwaysShowBack || GoRouter.of(context).canPop());
    final profile = ref.watch(authControllerProvider).profile;
    return PopScope(
      canPop:
          _allowPop ||
          (!showBack && widget.hasUnsavedChanges == null && !widget.busy),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: showBack
              ? AppIconButton(
                  tooltip: 'Back',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: widget.busy ? null : _back,
                )
              : null,
          title: widget.showTitle
              ? Text(widget.title, overflow: TextOverflow.ellipsis)
              : null,
          actionsPadding: const EdgeInsets.only(right: 10),
          actions: [
            ...widget.actions,
            if (widget.isRoleTab && widget.showSignOut && !showBack)
              InboxBell(enabled: !widget.busy),
            if (widget.isRoleTab && widget.showSignOut && !showBack)
              const SizedBox(width: 8),
            if (widget.showSignOut && !showBack)
              AppIconButton(
                tooltip: 'Account',
                icon: profile == null
                    ? const AppAvatar(
                        name: '',
                        radius: AppTheme.accountAvatarRadius,
                      )
                    : StaffPhotoAvatar(
                        profile: profile,
                        radius: AppTheme.accountAvatarRadius,
                      ),
                onPressed: widget.busy ? null : _showAccount,
              ),
          ],
        ),
        floatingActionButton: widget.floatingActionButton,
        body: _desktop(
          SafeArea(
            child: Column(
              children: [
                const OfflineBanner(),
                Expanded(
                  child: AdaptiveShell(
                    student: !widget.showSignOut,
                    child: widget.child,
                  ),
                ),
                if (widget.bottomBar != null) widget.bottomBar!,
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _desktop(Widget body) {
    final profile = ref.watch(authControllerProvider).profile;
    if (widget.isRoleTab ||
        widget.embedded ||
        !widget.showSignOut ||
        profile == null ||
        sizeClass(context) != AppSizeClass.expanded) {
      return body;
    }
    final home = profile.role.homePath;
    final paths = home == '/admin'
        ? ['/admin', '/admin/requests', '/admin/analytics', '/admin/reassign']
        : home == '/registrar'
        ? [
            '/registrar',
            '/registrar/final',
            '/registrar/requests',
            '/registrar/analytics',
          ]
        : ['/staff', '/staff/history'];
    final labels = home == '/admin'
        ? ['Staff', 'Requests', 'Analytics', 'Setup']
        : home == '/registrar'
        ? ['Verify', 'Confirm', 'Requests', 'Analytics']
        : ['Pending', 'History'];
    return Row(
      children: [
        SideNavRail(
          items: [
            for (final label in labels)
              NavigationDestination(
                icon: const Icon(Icons.chevron_right),
                label: label,
              ),
          ],
          selected: paths
              .lastIndexWhere(
                (p) =>
                    GoRouterState.of(context).uri.path == p ||
                    GoRouterState.of(context).uri.path.startsWith('$p/'),
              )
              .clamp(0, paths.length - 1),
          onSelected: (i) async {
            if (widget.busy) return;
            if ((widget.hasUnsavedChanges?.call() ?? false) &&
                !await showAppConfirmDialog(
                  context,
                  title: 'Discard changes?',
                  message: 'Leave this page and discard unsaved input?',
                  confirmLabel: 'Discard',
                )) {
              return;
            }
            if (mounted) context.go(paths[i]);
          },
        ),
        Expanded(child: body),
      ],
    );
  }
}
