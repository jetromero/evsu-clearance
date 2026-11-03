import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});
  @override
  ConsumerState<ChangePasswordScreen> createState() =>
      _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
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
      title: 'Set password?',
      message: 'Save your new password and sign in again?',
      confirmLabel: 'Set password',
    );
    if (!mounted) return;
    if (!accepted) {
      setState(() => _busy = false);
      return;
    }
    try {
      await ref
          .read(authControllerProvider.notifier)
          .completePasswordChange(_current.text, _next.text);
    } catch (error) {
      if (mounted) setState(() => _error = userMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AccountScaffold(
    title: 'Set your password',
    busy: _busy,
    hasUnsavedChanges: () =>
        [_current, _next, _confirm].any((c) => c.text.isNotEmpty),
    showSignOut: !_busy,
    child: SingleChildScrollView(
      padding: AppTheme.screenPadding,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(title: 'Secure your account'),
              const SizedBox(height: 12),
              Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Before continuing, replace your temporary password with one only you know. You will then sign in again.',
                    ),
                    const SizedBox(height: 24),
                    PasswordField(
                      controller: _current,
                      textInputAction: TextInputAction.next,
                      label: 'Current / temporary password',
                      enabled: !_busy,
                      validator: (value) => value == null || value.isEmpty
                          ? 'Enter your current password.'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    PasswordField(
                      controller: _next,
                      textInputAction: TextInputAction.next,
                      label: 'New password',
                      enabled: !_busy,
                      isNewPassword: true,
                      validator: (value) {
                        final text = value ?? '';
                        if (text.length < 12 ||
                            text.length > 128 ||
                            !RegExp(r'[a-z]').hasMatch(text) ||
                            !RegExp(r'[A-Z]').hasMatch(text) ||
                            !RegExp(r'[0-9]').hasMatch(text) ||
                            !RegExp(r'[^a-zA-Z0-9\s]').hasMatch(text)) {
                          return 'Use 12–128 characters with upper/lowercase, a number and symbol.';
                        }
                        return text == _current.text
                            ? 'Choose a different password.'
                            : null;
                      },
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Use 12–128 characters, including uppercase, lowercase, a number, and a symbol.',
                    ),
                    const SizedBox(height: 12),
                    PasswordField(
                      controller: _confirm,
                      label: 'Confirm new password',
                      enabled: !_busy,
                      isNewPassword: true,
                      validator: (value) =>
                          value != _next.text || (value?.isEmpty ?? true)
                          ? 'Passwords must match.'
                          : null,
                    ),
                    if (_error != null) InlineMessage(_error!, isError: true),
                    const SizedBox(height: 24),
                    PrimaryButton(
                      label: _busy ? 'Updating password…' : 'Set password',
                      icon: Icons.lock_reset,
                      onPressed: _busy ? null : _submit,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
