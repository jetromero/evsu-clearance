import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/form_validation.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/app_confirm_dialog.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/password_field.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/section_header.dart';
import '../application/auth_controller.dart';

class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key});
  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !validateAppForm(_form)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final accepted = await showAppConfirmDialog(
      context,
      title: 'Reset password?',
      message: 'Save your new password and sign in again?',
      confirmLabel: 'Reset password',
    );
    if (!mounted) return;
    if (!accepted) {
      setState(() => _busy = false);
      return;
    }
    try {
      await ref
          .read(authControllerProvider.notifier)
          .finishPasswordRecovery(_password.text);
    } catch (error) {
      if (mounted) setState(() => _error = userMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestAgain() async {
    final router = GoRouter.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authControllerProvider.notifier).signOut();
      if (mounted) router.go('/auth/forgot-password');
    } catch (error) {
      if (mounted) setState(() => _error = userMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(authControllerProvider);
    final valid = access.status == AccessStatus.ready && access.isRecovery;
    return AccountScaffold(
      title: 'Set new password',
      busy: _busy,
      hasUnsavedChanges: () =>
          _password.text.isNotEmpty || _confirm.text.isNotEmpty,
      showSignOut: valid && !_busy,
      child: SingleChildScrollView(
        padding: AppTheme.screenPadding,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionHeader(
                  title: valid
                      ? 'Choose a new password'
                      : 'Reset link unavailable',
                ),
                const SizedBox(height: 12),
                valid
                    ? Form(
                        key: _form,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Set a password for ${access.profile!.email}. You will then sign in again.',
                            ),
                            const SizedBox(height: 24),
                            PasswordField(
                              controller: _password,
                              textInputAction: TextInputAction.next,
                              label: 'New password',
                              enabled: !_busy,
                              isNewPassword: true,
                              validator: (value) {
                                final text = value ?? '';
                                return text.length < 12 ||
                                        text.length > 128 ||
                                        !RegExp(r'[a-z]').hasMatch(text) ||
                                        !RegExp(r'[A-Z]').hasMatch(text) ||
                                        !RegExp(r'[0-9]').hasMatch(text) ||
                                        !RegExp(
                                          r'[^a-zA-Z0-9\s]',
                                        ).hasMatch(text)
                                    ? 'Use 12–128 characters with upper/lowercase, a number and symbol.'
                                    : null;
                              },
                            ),
                            const SizedBox(height: 12),
                            PasswordField(
                              controller: _confirm,
                              label: 'Confirm new password',
                              enabled: !_busy,
                              isNewPassword: true,
                              validator: (value) =>
                                  value != _password.text ||
                                      (value?.isEmpty ?? true)
                                  ? 'Passwords must match.'
                                  : null,
                            ),
                            if (_error != null)
                              InlineMessage(_error!, isError: true),
                            const SizedBox(height: 24),
                            PrimaryButton(
                              label: _busy
                                  ? 'Updating password...'
                                  : 'Save new password',
                              icon: Icons.lock_reset,
                              onPressed: _busy ? null : _submit,
                            ),
                          ],
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          InlineMessage(
                            access.message ??
                                'Request a new password reset email.',
                            isError: true,
                          ),
                          if (_error != null)
                            InlineMessage(_error!, isError: true),
                          PrimaryButton(
                            label: 'Request a new email',
                            icon: Icons.email_outlined,
                            onPressed: _busy ? null : _requestAgain,
                          ),
                        ],
                      ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
