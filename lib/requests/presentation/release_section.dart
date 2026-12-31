import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/config/supabase_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/approval_pin_sheet.dart';
import '../../core/widgets/app_confirm_dialog.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/design_widgets.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/secondary_button.dart';
import '../../core/widgets/inline_message.dart';
import '../data/release_authority.dart';

final releaseRecordProvider = FutureProvider.autoDispose.family<bool, String>((
  ref,
  id,
) async {
  final db = ref.watch(supabaseClientProvider);
  if (db == null) throw StateError('Unavailable');
  return await db
          .from('request_releases')
          .select('request_id')
          .eq('request_id', id)
          .maybeSingle() !=
      null;
});

class ReleaseSection extends ConsumerWidget {
  const ReleaseSection({
    super.key,
    required this.requestId,
    this.enabled = true,
    this.onChanged,
  });
  final String requestId;
  final bool enabled;
  final VoidCallback? onChanged;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canRelease =
        ref.watch(releaseAuthorityProvider).asData?.value == true;
    return ref
        .watch(releaseRecordProvider(requestId))
        .when(
          loading: () => const SizedBox.shrink(),
          error: (_, _) => TextButton(
            onPressed: () => ref.invalidate(releaseRecordProvider(requestId)),
            child: const Text('Retry release status'),
          ),
          data: (released) => Padding(
            padding: const EdgeInsets.only(top: 24),
            child: released
                ? const Text('Already released')
                : !canRelease
                ? const SizedBox.shrink()
                : PrimaryButton(
                    label: 'Release',
                    onPressed: !enabled
                        ? null
                        : () async {
                            await showAppBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              isDismissible: false,
                              enableDrag: false,
                              builder: (_) => _ReleaseForm(id: requestId),
                            );
                            ref.invalidate(releaseRecordProvider(requestId));
                            onChanged?.call();
                          },
                  ),
          ),
        );
  }
}

class _ReleaseForm extends ConsumerStatefulWidget {
  const _ReleaseForm({required this.id});
  final String id;
  @override
  ConsumerState<_ReleaseForm> createState() => _ReleaseFormState();
}

class _ReleaseFormState extends ConsumerState<_ReleaseForm> {
  final _name = TextEditingController(), _note = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _checked = false, _busy = false, _saved = false;
  String? _error;
  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _cancel() async {
    if (_busy) return;
    if ((_name.text.isEmpty && _note.text.isEmpty && !_checked) ||
        await showAppConfirmDialog(
          context,
          title: 'Discard changes?',
          message: 'Discard the claimant details?',
          confirmLabel: 'Discard',
        )) {
      if (mounted) {
        setState(() => _saved = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.pop(context);
        });
      }
    }
  }

  Future<void> _release() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final accepted = await showAppConfirmDialog(
      context,
      title: 'Release clearance?',
      message: 'Record this clearance as claimed?',
      confirmLabel: 'Release',
    );
    if (!mounted) return;
    if (!accepted) {
      setState(() => _busy = false);
      return;
    }
    try {
      final result = await showApprovalPinSheet(
        context,
        ref,
        requestId: widget.id,
        action: 'release',
        rpc: 'release_clearance_request',
        params: {
          'p_request_id': widget.id,
          'p_claimant_name': _name.text.trim(),
          'p_id_checked': _checked,
          'p_note': _note.text.trim(),
        },
      );
      if (result != null && mounted) {
        setState(() => _saved = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.pop(context);
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not confirm release. Refresh before trying again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _saved,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _cancel();
    },
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Padding(
          padding: AppTheme.screenPadding,
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Release clearance',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 16),
                AppTextField(
                  label: 'Claimant name',
                  controller: _name,
                  maxLength: 150,
                  enabled: !_busy,
                  validator: (v) => (v ?? '').trim().isEmpty
                      ? 'Enter the claimant name.'
                      : null,
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('ID checked'),
                  value: _checked,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _checked = v ?? false),
                ),
                AppTextField(
                  label: 'Note (optional)',
                  controller: _note,
                  maxLength: 2000,
                  enabled: !_busy,
                  maxLines: 3,
                ),
                if (_error != null) InlineMessage(_error!, isError: true),
                PrimaryButton(
                  label: 'Release',
                  isLoading: _busy,
                  onPressed: _busy ? null : _release,
                ),
                SecondaryButton(
                  label: 'Cancel',
                  onPressed: _busy ? null : _cancel,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
