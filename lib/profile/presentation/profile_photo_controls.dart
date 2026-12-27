import 'dart:async';

import '../../core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/domain/staff_profile.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/app_confirm_dialog.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/secondary_button.dart';
import '../data/profile_photo_repository.dart';
import '../data/photo_diagnostics.dart';
import 'photo_picker.dart';

/// Shared by first-login onboarding and Profile, including the same crop flow.
class ProfilePhotoControls extends ConsumerStatefulWidget {
  const ProfilePhotoControls({
    super.key,
    required this.profile,
    this.onSaved,
    this.onBusy,
    this.chooseLabel = 'Change photo',
    this.enabled = true,
  });
  final StaffProfile profile;
  final VoidCallback? onSaved;
  final ValueChanged<bool>? onBusy;
  final String chooseLabel;
  final bool enabled;
  @override
  ConsumerState<ProfilePhotoControls> createState() =>
      _ProfilePhotoControlsState();
}

class _ProfilePhotoControlsState extends ConsumerState<ProfilePhotoControls> {
  bool _busy = false;
  bool _saving = false;
  String? _error;

  bool get _sameAccount {
    final access = ref.read(authControllerProvider);
    return access.status == AccessStatus.ready &&
        !access.isRecovery &&
        access.profile?.id == widget.profile.id &&
        access.profile?.mustChangePassword == false;
  }

  Future<void> _change() async {
    if (_busy || !widget.enabled || !_sameAccount) return;
    AppHaptics.lightImpact();
    setState(() {
      _busy = true;
      _saving = true;
      _error = null;
    });
    widget.onBusy?.call(true);
    try {
      final photo = await ref.read(chooseProfilePhotoProvider)(context);
      if (photo == null || !mounted || !_sameAccount) return;
      await ref
          .read(profilePhotoRepositoryProvider)
          .upload(
            widget.profile.id,
            photo,
            previousPath: widget.profile.photoPath,
          );
      if (!mounted || !_sameAccount) return;
      await photoStep(
        'profile_refresh',
        () => ref.read(authControllerProvider.notifier).refresh(),
      );
      if (mounted && _sameAccount) widget.onSaved?.call();
    } catch (error) {
      if (mounted) {
        unawaited(ref.read(photoDiagnosticsProvider).record(error, 'pick'));
        setState(() => _error = photoUploadMessage);
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _saving = false;
        });
        widget.onBusy?.call(false);
      }
    }
  }

  Future<void> _remove() async {
    if (_busy || !_sameAccount || widget.profile.photoPath == null) return;
    setState(() => _busy = true);
    widget.onBusy?.call(true);
    try {
      final accepted = await showAppConfirmDialog(
        context,
        title: 'Remove profile photo?',
        message:
            'Your avatar will use its default image. You can add another photo anytime.',
        confirmLabel: 'Remove',
        destructive: true,
      );
      if (!accepted || !mounted || !_sameAccount) return;
      setState(() => _saving = true);
      await ref
          .read(profilePhotoRepositoryProvider)
          .remove(widget.profile.id, widget.profile.photoPath!);
      if (mounted && _sameAccount) {
        await ref.read(authControllerProvider.notifier).refresh();
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = '${userMessage(error)} Tap Remove photo to retry.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _saving = false;
        });
        widget.onBusy?.call(false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_error != null) InlineMessage(_error!, isError: true),
      PrimaryButton(
        label: _saving ? 'Updating photo...' : widget.chooseLabel,
        icon: Icons.photo_library_outlined,
        isLoading: _saving,
        onPressed: _busy || !widget.enabled ? null : _change,
      ),
      if (widget.profile.photoPath != null)
        SecondaryButton(
          label: 'Remove photo',
          onPressed: _busy || !widget.enabled ? null : _remove,
        ),
    ],
  );
}
