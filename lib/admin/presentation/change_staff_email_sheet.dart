import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/domain/staff_profile.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/utils/form_validation.dart';
import '../../core/widgets/app_confirm_dialog.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/secondary_button.dart';
import '../data/admin_repository.dart';

class ChangeStaffEmailSheet extends ConsumerStatefulWidget {
  const ChangeStaffEmailSheet({super.key, required this.profile});
  final StaffProfile profile;
  @override
  ConsumerState<ChangeStaffEmailSheet> createState() =>
      _ChangeStaffEmailSheetState();
}

class _ChangeStaffEmailSheetState extends ConsumerState<ChangeStaffEmailSheet> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.profile.email);
  bool _busy = false;
  bool _canClose = false;
  String? _error;
  bool get _dirty => _email.text.trim().toLowerCase() != widget.profile.email;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    if (_busy) return;
    final close =
        !_dirty ||
        await showAppConfirmDialog(
          context,
          title: 'Discard changes?',
          message: 'Your unsaved email change will be lost.',
          confirmLabel: 'Discard',
          destructive: true,
        );
    if (!mounted || !close) return;
    setState(() => _canClose = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context, false);
    });
  }

  Future<void> _save() async {
    if (_busy || !validateAppForm(_form)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final email = _email.text.trim().toLowerCase();
    final accepted = await showAppConfirmDialog(
      context,
      title: 'Change staff email?',
      message:
          'Change ${widget.profile.fullName}\'s sign-in email to $email? They must sign in again. A notice will be sent to their old email address.',
      confirmLabel: 'Change email',
    );
    if (!mounted) return;
    if (!accepted) {
      setState(() => _busy = false);
      return;
    }
    try {
      await ref
          .read(adminRepositoryProvider)
          .changeEmail(widget.profile.id, email);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _canClose = true;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pop(context, true);
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = userMessage(error);
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _canClose || (!_busy && !_dirty),
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _close();
    },
    child: SafeArea(
      child: SingleChildScrollView(
        padding: AppTheme.screenPadding.add(
          EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        ),
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Change email',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Text('Staff account: ${widget.profile.fullName}'),
              const SizedBox(height: 24),
              AppTextField(
                label: 'New staff email',
                controller: _email,
                enabled: !_busy,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                autocorrect: false,
                onSubmitted: _save,
                onChanged: (_) => setState(() {}),
                validator: (value) {
                  final email = value?.trim().toLowerCase() ?? '';
                  if (!RegExp(
                        r'^[^\s<>@,;]+@[^\s<>@,;]+\.[^\s<>@,;]+$',
                      ).hasMatch(email) ||
                      email.length > 254) {
                    return 'Enter a valid email address.';
                  }
                  return email == widget.profile.email
                      ? 'Enter a different email address.'
                      : null;
                },
              ),
              if (_error != null) InlineMessage(_error!, isError: true),
              const SizedBox(height: 24),
              PrimaryButton(
                label: _busy ? 'Changing email...' : 'Change email',
                onPressed: _busy ? null : _save,
              ),
              const SizedBox(height: 12),
              SecondaryButton(
                label: 'Cancel',
                onPressed: _busy ? null : _close,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
