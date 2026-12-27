import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/config/supabase_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/app_confirm_dialog.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/secondary_button.dart';

typedef VoidRequest = Future<void> Function(Map<String, dynamic> params);
final voidRequestProvider = Provider<VoidRequest>(
  (ref) => (params) async {
    final db = ref.read(supabaseClientProvider);
    if (db == null) throw const AppException('Service unavailable.');
    await db.rpc('void_clearance_request', params: params);
  },
);

/// The expected server timestamp prevents a stale screen voiding a request
/// another office has just changed. No record or file is deleted.
class VoidRequestForm extends ConsumerStatefulWidget {
  const VoidRequestForm({super.key, required this.data});
  final Map<String, dynamic> data;
  @override
  ConsumerState<VoidRequestForm> createState() => _VoidRequestFormState();
}

class _VoidRequestFormState extends ConsumerState<VoidRequestForm> {
  final _reason = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _busy = false, _saving = false, _closing = false;
  String? _error;
  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _close(bool saved) {
    setState(() => _closing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context, saved);
    });
  }

  Future<void> _cancel() async {
    if (_busy) return;
    setState(() => _busy = true);
    final discard =
        _reason.text.trim().isEmpty ||
        await showAppConfirmDialog(
          context,
          title: 'Discard changes?',
          message: 'Discard the void reason?',
          confirmLabel: 'Discard',
        );
    if (!mounted) return;
    setState(() => _busy = false);
    if (discard) _close(false);
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final confirmed = await showAppConfirmDialog(
      context,
      title: 'Void request?',
      message:
          'Void ${widget.data['reference_code']}? It will leave the work queues and its QR will be invalid. Its history will be kept.',
      confirmLabel: 'Void',
      destructive: true,
    );
    if (!mounted) return;
    if (!confirmed) {
      setState(() => _busy = false);
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(voidRequestProvider)({
        'p_request_id': widget.data['id'],
        'p_reason': _reason.text.trim(),
        'p_expected_status': widget.data['status'],
        'p_expected_updated_at': widget.data['updated_at'],
      });
      if (mounted) _close(true);
    } catch (error) {
      if (mounted) setState(() => _error = userMessage(error));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _closing,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _cancel();
    },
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
            Text('Void request', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            const Text(
              'For a duplicate, wrong student, or mistaken submission. The reason stays in the record.',
            ),
            const SizedBox(height: 16),
            AppTextField(
              label: 'Reason',
              controller: _reason,
              maxLength: 2000,
              maxLines: 4,
              enabled: !_busy,
              validator: (value) => (value ?? '').trim().isEmpty
                  ? 'Enter a reason for voiding this request.'
                  : null,
            ),
            if (_error != null) InlineMessage(_error!, isError: true),
            const SizedBox(height: 16),
            PrimaryButton(
              label: _saving ? 'Voiding...' : 'Void request',
              isLoading: _saving,
              onPressed: _busy ? null : _save,
            ),
            SecondaryButton(label: 'Cancel', onPressed: _busy ? null : _cancel),
          ],
        ),
      ),
    ),
  );
}
