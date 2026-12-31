import '../../core/widgets/design_widgets.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/form_validation.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/otp_field.dart';
import '../application/auth_controller.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/app_confirm_dialog.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/section_header.dart';
import '../data/auth_repository.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _busy = false;
  bool _sent = false;
  String? _error;
  int _seconds = 0;
  Timer? _timer;
  bool _enterCode = false;
  bool _invite = false;
  String _code = '';
  bool _verifying = false;

  Future<void> _verify() async {
    if (_busy || _code.length != 6 || !validateAppForm(_form)) return;
    setState(() {
      _busy = true;
      _verifying = true;
      _error = null;
    });
    try {
      await ref
          .read(authControllerProvider.notifier)
          .verifyRecoveryCode(_email.text, _code, invite: _invite);
    } catch (error) {
      if (mounted) setState(() => _error = userMessage(error));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _verifying = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy || !validateAppForm(_form)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final accepted = await showAppConfirmDialog(
      context,
      title: 'Reset password?',
      message: 'Send a password reset link to your staff email?',
      confirmLabel: 'Send email',
    );
    if (!mounted) return;
    if (!accepted) {
      setState(() => _busy = false);
      return;
    }
    try {
      await ref.read(authRepositoryProvider).sendPasswordReset(_email.text);
      if (!mounted) return;
      setState(() {
        _sent = true;
        _seconds = 60;
      });
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        setState(() => _seconds--);
        if (_seconds == 0) timer.cancel();
      });
    } catch (error) {
      // Do not reveal whether an email belongs to an existing staff account.
      if (mounted) {
        setState(() => _error = userMessage(error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AccountScaffold(
    title: 'Forgot password?',
    busy: _busy,
    hasUnsavedChanges: () => !_sent && _email.text.isNotEmpty,
    showSignOut: false,
    child: SingleChildScrollView(
      padding: AppTheme.screenPadding,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(title: 'Reset your password'),
              const SizedBox(height: 12),
              Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Enter your staff email. Open the newest email on any browser or device, or enter its 6-digit code here.',
                    ),
                    const SizedBox(height: 24),
                    AppTextField(
                      controller: _email,
                      enabled: !_busy,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      label: 'Email',
                      validator: (value) =>
                          RegExp(
                            r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                          ).hasMatch(value?.trim() ?? '')
                          ? null
                          : 'Enter your email address.',
                    ),
                    if (_sent)
                      const InlineMessage(
                        'If an account exists for this email, a password reset link has been requested. Check your inbox and spam folder.',
                      ),
                    if (_error != null) InlineMessage(_error!, isError: true),
                    const SizedBox(height: 24),
                    PrimaryButton(
                      label: _busy && !_verifying
                          ? 'Sending email...'
                          : _seconds > 0
                          ? 'Resend in ${_seconds}s'
                          : 'Send reset email',
                      icon: Icons.email_outlined,
                      onPressed:
                          _busy ||
                              _seconds > 0 ||
                              !ref.watch(authRepositoryProvider).isConfigured
                          ? null
                          : _send,
                    ),
                    AppTextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() => _enterCode = !_enterCode),
                      child: const Text('I have an email code'),
                    ),
                    if (_enterCode) ...[
                      const SizedBox(height: 12),
                      const Text('6-digit email code'),
                      const SizedBox(height: 8),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _invite,
                        onChanged: _busy
                            ? null
                            : (value) =>
                                  setState(() => _invite = value ?? false),
                        title: const Text(
                          'This code is from an invitation email',
                        ),
                      ),
                      OtpField(
                        enabled: !_busy,
                        onChanged: (value) {
                          setState(() => _code = value);
                          if (value.length == 6) _verify();
                        },
                      ),
                      const SizedBox(height: 12),
                      PrimaryButton(
                        label: _verifying ? 'Checking code...' : 'Verify code',
                        onPressed: _busy || _code.length != 6 ? null : _verify,
                      ),
                    ],
                    AppTextButton(
                      onPressed: _busy
                          ? null
                          : () async {
                              final accepted =
                                  _sent ||
                                  _email.text.isEmpty ||
                                  await showAppConfirmDialog(
                                    context,
                                    title: 'Discard changes?',
                                    message: 'Your unsaved input will be lost.',
                                    confirmLabel: 'Discard',
                                    destructive: true,
                                  );
                              if (context.mounted && accepted) {
                                context.go('/auth/login');
                              }
                            },
                      child: const Text('Back to staff login'),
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
