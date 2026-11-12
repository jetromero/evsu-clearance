import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/staff_profile.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/design_widgets.dart';
import '../../core/widgets/secondary_button.dart';
import '../data/profile_photo_repository.dart';
import 'profile_photo_controls.dart';
import 'photo_session_guard.dart';

/// Mounted in the role shell, after password setup and the required re-login.
class ProfilePhotoPromptHost extends ConsumerStatefulWidget {
  const ProfilePhotoPromptHost({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<ProfilePhotoPromptHost> createState() =>
      _ProfilePhotoPromptHostState();
}

class _ProfilePhotoPromptHostState
    extends ConsumerState<ProfilePhotoPromptHost> {
  bool _checking = false;
  final _checkedIds = <String>{};
  @override
  void initState() {
    super.initState();
    ref.listenManual(authControllerProvider, (_, next) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _check(next);
      });
    }, fireImmediately: true);
  }

  Future<void> _check(AccessState access) async {
    final profile = access.profile;
    if (_checking ||
        access.status != AccessStatus.ready ||
        access.isRecovery ||
        profile == null ||
        _checkedIds.contains(profile.id) ||
        profile.mustChangePassword ||
        profile.promptedForPhoto ||
        profile.photoPath != null) {
      return;
    }
    _checking = true;
    try {
      final claimed = await ref
          .read(profilePhotoRepositoryProvider)
          .claimPrompt();
      _checkedIds.add(profile.id);
      if (!mounted ||
          ref.read(authControllerProvider).profile?.id != profile.id) {
        return;
      }
      if (claimed) {
        await showAppBottomSheet<void>(
          context: context,
          useRootNavigator: true,
          useSafeArea: true,
          isScrollControlled: true,
          isDismissible: false,
          enableDrag: false,
          builder: (_) => PhotoSessionGuard(
            ownerId: profile.id,
            child: ProfilePhotoPrompt(profile: profile),
          ),
        );
      }
      if (mounted &&
          ref.read(authControllerProvider).profile?.id == profile.id) {
        await ref.read(authControllerProvider.notifier).refresh();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          AppSnackbar(
            content: Text('Photo setup: ${userMessage(error)}'),
            action: SnackBarAction(
              label: 'Retry',
              onPressed: () => _check(ref.read(authControllerProvider)),
            ),
          ),
        );
      }
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class ProfilePhotoPrompt extends StatefulWidget {
  const ProfilePhotoPrompt({super.key, required this.profile});
  final StaffProfile profile;
  @override
  State<ProfilePhotoPrompt> createState() => _ProfilePhotoPromptState();
}

class _ProfilePhotoPromptState extends State<ProfilePhotoPrompt> {
  bool _busy = false;
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: SingleChildScrollView(
      padding: AppTheme.screenPadding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Add a profile photo (optional)',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          Text(
            'You can change or remove your photo anytime from Profile.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 24),
          ProfilePhotoControls(
            profile: widget.profile,
            chooseLabel: 'Choose photo',
            onBusy: (busy) => setState(() => _busy = busy),
            onSaved: () => Navigator.pop(context),
          ),
          const SizedBox(height: 8),
          SecondaryButton(
            label: 'Skip',
            onPressed: _busy ? null : () => Navigator.pop(context),
          ),
        ],
      ),
    ),
  );
}
