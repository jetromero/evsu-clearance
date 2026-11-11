import '../../core/widgets/design_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/evsu_logo.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/password_field.dart';
import '../../core/widgets/primary_button.dart';
import '../application/auth_controller.dart';
import '../data/auth_repository.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final invalid = _form.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      await Scrollable.ensureVisible(invalid.first.context);
      return;
    }
    HapticFeedback.lightImpact();
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(authControllerProvider.notifier)
          .signIn(_email.text, _password.text);
    } catch (error) {
      if (mounted) setState(() => _error = userMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final configured = ref.watch(authRepositoryProvider).isConfigured;
    final message = ref.watch(authControllerProvider).message;
    return AccountScaffold(
      title: '',
      alwaysShowBack: true,
      busy: _busy,
      hasUnsavedChanges: () =>
          _email.text.isNotEmpty || _password.text.isNotEmpty,
      showSignOut: false,
      child: SingleChildScrollView(
        padding: AppTheme.screenPadding,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(child: EvsuLogo(size: 56)),
                const SizedBox(height: 24),
                Text('Welcome back', style: AppTheme.display),
                const SizedBox(height: 12),
                Form(
                  key: _form,
                  child: AutofillGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Sign in with the account provided by your Admin. Staff, Registrar, and Admin use this login.',
                        ),
                        if (!configured)
                          const InlineMessage(
                            'Sign-in is unavailable until Supabase is configured.',
                          ),
                        if (message != null) InlineMessage(message),
                        const SizedBox(height: 24),
                        AppTextField(
                          controller: _email,
                          enabled: !_busy && configured,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autocorrect: false,
                          autofillHints: const [AutofillHints.username],
                          label: 'Email',
                          validator: (value) =>
                              RegExp(
                                r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                              ).hasMatch(value?.trim() ?? '')
                              ? null
                              : 'Enter your email address.',
                        ),
                        const SizedBox(height: 12),
                        PasswordField(
                          controller: _password,
                          label: 'Password',
                          enabled: !_busy && configured,
                          validator: (value) => value == null || value.isEmpty
                              ? 'Enter your password.'
                              : null,
                        ),
                        if (_error != null)
                          InlineMessage(_error!, isError: true),
                        const SizedBox(height: 24),
                        PrimaryButton(
                          label: _busy ? 'Signing in...' : 'Sign in',
                          isLoading: _busy,
                          icon: Icons.login,
                          onPressed: _busy || !configured ? null : _submit,
                        ),
                        AppTextButton(
                          onPressed: _busy || !configured
                              ? null
                              : () => context.push('/auth/forgot-password'),
                          child: const Text('Forgot password?'),
                        ),
                        const SizedBox(height: 20),
                        const Text(
                          'Accounts are created by the Admin. Contact your Admin if you need access or help signing in.',
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
