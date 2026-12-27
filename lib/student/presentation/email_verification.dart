import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/widgets/otp_field.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/design_widgets.dart';
export '../../core/widgets/otp_field.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/secondary_button.dart';
import '../../core/theme/app_theme.dart';
import '../data/student_repository.dart';

class EmailVerification extends ConsumerStatefulWidget {
  const EmailVerification({
    super.key,
    required this.emailController,
    required this.onVerified,
    this.enabled = true,
    this.purpose = 'submit',
    this.website,
  });
  final TextEditingController emailController;
  final ValueChanged<String?> onVerified;
  final bool enabled;
  final String purpose;
  final String Function()? website;
  @override
  ConsumerState<EmailVerification> createState() => _EmailVerificationState();
}

class _EmailVerificationState extends ConsumerState<EmailVerification> {
  final _code = TextEditingController();
  Timer? _timer, _expiry;
  int _remaining = 0;
  String? _id, _error;
  bool _busy = false, _verified = false, _verifying = false;
  @override
  void dispose() {
    _timer?.cancel();
    _expiry?.cancel();
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    widget.onVerified(null);
    setState(() => _verified = false);
    try {
      final id = await ref
          .read(studentRepositoryProvider)
          .sendOtp(
            widget.emailController.text,
            purpose: widget.purpose,
            website: widget.website?.call() ?? '',
          );
      if (!mounted) return;
      setState(() {
        _id = id;
        _verified = false;
        _remaining = 60;
        _code.clear();
      });
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        setState(() => _remaining--);
        if (_remaining <= 0) timer.cancel();
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is AppException
              ? e.message
              : 'Could not send the code. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    if (_busy || _id == null || _code.text.length != 6) return;
    setState(() {
      _busy = true;
      _verifying = true;
      _error = null;
    });
    try {
      final token = await ref
          .read(studentRepositoryProvider)
          .verifyOtp(
            widget.emailController.text,
            _id!,
            _code.text,
            purpose: widget.purpose,
          );
      if (!mounted) return;
      setState(() => _verified = true);
      widget.onVerified(token);
      _expiry?.cancel();
      _expiry = Timer(const Duration(minutes: 30), () {
        if (!mounted) return;
        setState(() {
          _verified = false;
          _error = 'Verification expired. Request a new code.';
        });
        widget.onVerified(null);
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is AppException
              ? e.message
              : 'Could not verify the code. Try again.',
        );
      }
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
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppTextField(
        label: 'Email',
        controller: widget.emailController,
        enabled: widget.enabled && !_busy && !_verified,
        keyboardType: TextInputType.emailAddress,
        autocorrect: false,
        validator: (v) =>
            RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v?.trim() ?? '')
            ? null
            : 'Enter a valid email address.',
        onChanged: (_) {
          _expiry?.cancel();
          setState(() {
            _verified = false;
            _id = null;
          });
          widget.onVerified(null);
        },
      ),
      if (_verified) ...[
        Row(
          children: [
            const Flexible(
              child: Text('Email verified', textAlign: TextAlign.left),
            ),
            const SizedBox(width: 8),
            AppTextButton(
              onPressed: widget.enabled && !_busy
                  ? () {
                      _expiry?.cancel();
                      setState(() {
                        _verified = false;
                        _id = null;
                        _code.clear();
                      });
                      widget.onVerified(null);
                    }
                  : null,
              child: const Text('Change email'),
            ),
          ],
        ),
      ] else ...[
        if (_id != null) ...[
          const SizedBox(height: 12),
          Text(
            'Enter the 6-digit code we sent to ${widget.emailController.text.trim()}',
            style: AppTheme.requestMetadata,
            textAlign: TextAlign.left,
          ),
          const SizedBox(height: 8),
          OtpField(
            key: ValueKey(_id),
            enabled: widget.enabled && !_busy,
            onChanged: (value) {
              _code.text = value;
              if (value.length == 6) _verify();
            },
          ),
        ],
        const SizedBox(height: 8),
        if (_remaining > 0)
          Text(
            'Resend code in ${_remaining}s',
            style: AppTheme.requestMetadata,
            textAlign: TextAlign.left,
          )
        else
          Align(
            alignment: Alignment.centerLeft,
            child: AppTextButton(
              onPressed: widget.enabled && !_busy ? _send : null,
              child: Text(
                _busy && !_verifying
                    ? 'Sending code...'
                    : _id == null
                    ? 'Send code'
                    : 'Resend code',
              ),
            ),
          ),
        if (_id != null) ...[
          const SizedBox(height: 12),
          SecondaryButton(
            label: 'Verify email',
            isLoading: _verifying,
            onPressed: widget.enabled && !_busy ? _verify : null,
          ),
        ],
      ],
      if (_error != null) InlineMessage(_error!, isError: true),
    ],
  );
}

class FindReferencesDialog extends ConsumerStatefulWidget {
  const FindReferencesDialog({super.key});
  @override
  ConsumerState<FindReferencesDialog> createState() =>
      _FindReferencesDialogState();
}

class _FindReferencesDialogState extends ConsumerState<FindReferencesDialog> {
  final _email = TextEditingController();
  String? _token, _message;
  bool _busy = false, _sent = false;
  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Find my reference number'),
    content: SingleChildScrollView(
      child: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_sent)
              EmailVerification(
                emailController: _email,
                purpose: 'recover',
                enabled: !_busy,
                onVerified: (v) => setState(() => _token = v),
              ),
            if (_message != null) Text(_message!),
            if (!_sent)
              PrimaryButton(
                label: 'Email my references',
                isLoading: _busy,
                onPressed: _token == null || _busy
                    ? null
                    : () async {
                        setState(() => _busy = true);
                        try {
                          await ref
                              .read(studentRepositoryProvider)
                              .findReferences(_token!);
                          if (mounted) {
                            setState(() {
                              _sent = true;
                              _message =
                                  'Check your inbox for your reference numbers. If you do not see the email, check Spam.';
                            });
                          }
                        } catch (e) {
                          if (mounted) {
                            setState(
                              () => _message = e is AppException
                                  ? e.message
                                  : 'Could not send the email. Try again.',
                            );
                          }
                        } finally {
                          if (mounted) {
                            setState(() {
                              _busy = false;
                              _token = null;
                            });
                          }
                        }
                      },
              ),
          ],
        ),
      ),
    ),
    actions: [
      AppTextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );
}
