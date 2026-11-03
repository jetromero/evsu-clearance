import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../auth/application/auth_controller.dart';
import '../theme/app_theme.dart';
import '../utils/app_error.dart';
import 'app_confirm_dialog.dart';
import 'evsu_logo.dart';
import 'offline_banner.dart';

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
  });
  final String title;
  final Widget child;
  final bool showSignOut;
  final List<Widget> actions;
  final bool alwaysShowBack;
  final String backFallback;
  final bool Function()? hasUnsavedChanges;
  final bool busy;

  @override
  ConsumerState<AccountScaffold> createState() => _AccountScaffoldState();
}

class _AccountScaffoldState extends ConsumerState<AccountScaffold> {
  bool _allowPop = false;
  bool _asking = false;
  bool _loggingOut = false;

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
      messenger.showSnackBar(SnackBar(content: Text(userMessage(error))));
    } finally {
      _loggingOut = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final showBack = widget.alwaysShowBack || GoRouter.of(context).canPop();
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
              ? IconButton(
                  tooltip: 'Back',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: widget.busy ? null : _back,
                )
              : null,
          title: Row(
            children: [
              const EvsuLogo(size: 32),
              const SizedBox(width: 8),
              Expanded(
                child: Text(widget.title, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
          actions: [
            ...widget.actions,
            if (widget.showSignOut)
              IconButton(
                tooltip: 'Log out',
                icon: const Icon(Icons.logout),
                onPressed: _logout,
              ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              const OfflineBanner(),
              Expanded(child: widget.child),
            ],
          ),
        ),
      ),
    );
  }
}
