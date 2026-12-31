import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/approval_repository.dart';
import '../theme/app_theme.dart';
import '../utils/app_error.dart';
import 'design_widgets.dart';
import 'inline_message.dart';
import 'otp_field.dart';
import 'primary_button.dart';
import 'secondary_button.dart';

typedef PinSend = Future<void> Function(String request, String action);
typedef PinAct = Future<Map<String, dynamic>> Function(String pin);

Future<Map<String, dynamic>?> showApprovalPinSheet(
  BuildContext context,
  WidgetRef ref, {
  required String requestId,
  required String action,
  required String rpc,
  required Map<String, dynamic> params,
}) async {
  final repository = ref.read(approvalRepositoryProvider);
  if (!await repository.pinRequired(requestId, action)) {
    final result = await repository.act(rpc, {...params, 'p_pin': null});
    if (result['error'] != null) throw AppException(result['error'].toString());
    return result;
  }
  if (!context.mounted) return null;
  final result = await showAppBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    builder: (_) => ApprovalPinSheet(
      requestId: requestId,
      action: action,
      send: repository.sendPin,
      act: (pin) => repository.act(rpc, {...params, 'p_pin': pin}),
    ),
  );
  // A lost response may already have saved the decision. Let the owning screen
  // reload current authority/status before it offers another attempt.
  if (result?['approval_error'] case final Object error) throw error;
  return result;
}

class ApprovalPinSheet extends StatefulWidget {
  const ApprovalPinSheet({
    super.key,
    required this.requestId,
    required this.action,
    required this.send,
    required this.act,
  });
  final String requestId, action;
  final PinSend send;
  final PinAct act;
  @override
  State<ApprovalPinSheet> createState() => _ApprovalPinSheetState();
}

class _ApprovalPinSheetState extends State<ApprovalPinSheet> {
  Timer? _timer;
  DateTime? _expires, _resend;
  String _pin = '';
  String? _error;
  bool _busy = false, _sent = false;
  int _attempts = 0, _generation = 0;
  int get _cooldown => _resend == null
      ? 0
      : (_resend!.difference(DateTime.now()).inMilliseconds / 1000)
            .ceil()
            .clamp(0, 60);
  bool get _expired => _expires != null && !DateTime.now().isBefore(_expires!);
  String get _label => switch (widget.action) {
    'verify' => 'Verify',
    'confirm' => 'Confirm',
    'release' => 'Release',
    _ => 'Approve',
  };
  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    _send();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy || _cooldown > 0) return;
    setState(() {
      _busy = true;
      _error = null;
      _sent = false;
      _expires = null;
      _pin = '';
      _generation++;
      _resend = DateTime.now().add(const Duration(seconds: 60));
    });
    try {
      await widget.send(widget.requestId, widget.action);
      if (mounted) {
        setState(() {
          _sent = true;
          _expires = DateTime.now().add(const Duration(minutes: 10));
          _attempts = 0;
          _pin = '';
          _generation++;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = "We couldn't send the PIN. Try again.");
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (_busy || !_sent || _expired || _attempts >= 5 || _pin.length != 6) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.act(_pin);
      if (!mounted) return;
      if (result['error'] != null) {
        setState(() {
          _attempts++;
          _pin = '';
          _generation++;
          _error = _attempts >= 5
              ? 'Too many attempts. Request a new PIN.'
              : result['error'].toString();
        });
      } else {
        setState(() => _busy = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.pop(context, result);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.pop(context, {'approval_error': e});
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Padding(
          padding: AppTheme.screenPadding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                "Confirm it's you",
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Text(
                _sent
                    ? 'We sent a 6-digit PIN to your email'
                    : _busy
                    ? 'Sending a PIN to your email...'
                    : 'Wait for the countdown, then resend. The 60-second wait also applies after another approval action.',
                style: AppTheme.requestProgram,
              ),
              const SizedBox(height: 16),
              OtpField(
                key: ValueKey(_generation),
                enabled: !_busy && _sent && !_expired && _attempts < 5,
                onChanged: (value) {
                  setState(() => _pin = value);
                  if (value.length == 6) unawaited(_submit());
                },
              ),
              if (_expired)
                const InlineMessage(
                  'PIN expired. Request a new PIN.',
                  isError: true,
                ),
              if (_error != null) InlineMessage(_error!, isError: true),
              TextButton(
                onPressed: _busy || _cooldown > 0 ? null : _send,
                child: Text(
                  _cooldown > 0 ? 'Resend PIN in ${_cooldown}s' : 'Resend PIN',
                ),
              ),
              PrimaryButton(
                label: _busy ? 'Please wait...' : _label,
                isLoading: _busy,
                onPressed:
                    _busy ||
                        !_sent ||
                        _expired ||
                        _attempts >= 5 ||
                        _pin.length != 6
                    ? null
                    : _submit,
              ),
              SecondaryButton(
                label: 'Cancel',
                onPressed: _busy ? null : () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
