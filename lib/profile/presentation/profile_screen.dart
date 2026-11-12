import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/data/auth_repository.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/app_confirm_dialog.dart';
import '../../core/widgets/design_widgets.dart';
import '../../core/widgets/secondary_button.dart';
import 'profile_photo_controls.dart';
import 'staff_photo_avatar.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});
  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _busy = false;
  Future<void> _password() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final accepted = await showAppConfirmDialog(
        context,
        title: 'Reset password?',
        message: 'Send a password reset link to your staff email?',
        confirmLabel: 'Send email',
      );
      if (!accepted || !mounted) return;
      final email = ref.read(authControllerProvider).profile!.email;
      await ref.read(authRepositoryProvider).sendPasswordReset(email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const AppSnackbar(
            content: Text('Check your email for the password reset link.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(AppSnackbar(content: Text(userMessage(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(authControllerProvider).profile;
    return AccountScaffold(
      title: 'Profile',
      alwaysShowBack: true,
      busy: _busy,
      backFallback: profile?.role.homePath ?? '/',
      child: profile == null
          ? const SizedBox.shrink()
          : SingleChildScrollView(
              padding: AppTheme.screenPadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: StaffPhotoAvatar(
                      profile: profile,
                      radius: AppTheme.profileAvatarRadius,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    profile.fullName,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(profile.email),
                  Text(
                    profile.positionName ?? profile.role.label,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 24),
                  ProfilePhotoControls(
                    profile: profile,
                    enabled: !_busy,
                    onBusy: (busy) => setState(() => _busy = busy),
                  ),
                  const SizedBox(height: 12),
                  SecondaryButton(
                    label: 'Change password',
                    onPressed: _busy ? null : _password,
                  ),
                ],
              ),
            ),
    );
  }
}
