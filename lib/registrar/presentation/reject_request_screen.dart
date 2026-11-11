import '../../core/widgets/design_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/app_confirm_dialog.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/loading_skeleton.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/secondary_button.dart';
import '../../core/widgets/section_header.dart';
import '../data/registrar_repository.dart';

class RejectRequestScreen extends ConsumerStatefulWidget {
  const RejectRequestScreen({
    super.key,
    required this.requestId,
    this.status = 'submitted',
    this.step,
  });
  final String requestId;
  final String status;
  final int? step;
  @override
  ConsumerState<RejectRequestScreen> createState() =>
      _RejectRequestScreenState();
}

class _RejectRequestScreenState extends ConsumerState<RejectRequestScreen> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  final _reasonKey = GlobalKey();
  bool _busy = false, _confirming = false;
  String? _error;
  String get _backFallback => widget.status == 'awaiting_final_confirmation'
      ? '/registrar/final'
      : widget.status == 'in_progress'
      ? '/requests'
      : '/registrar';
  ({String id, String status, int? step}) get _target =>
      (id: widget.requestId, status: widget.status, step: widget.step);

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit(RegistrarRequest request) async {
    if (_busy || _confirming) return;
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) {
      Scrollable.ensureVisible(_reasonKey.currentContext!);
      return;
    }
    setState(() => _confirming = true);
    final accepted = await showAppConfirmDialog(
      context,
      title: 'Reject request?',
      message:
          '${request.name} will see the reason you entered on their status screen and can correct their request before resubmitting.',
      confirmLabel: 'Reject',
      destructive: true,
    );
    if (!mounted) return;
    setState(() => _confirming = false);
    if (!accepted) return;
    HapticFeedback.lightImpact();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(registrarRepositoryProvider)
          .reject(
            request.id,
            _reason.text,
            status: widget.status,
            step: widget.step,
          );
      if (!mounted) return;
      ref.invalidate(registrarQueueProvider);
      ref.invalidate(registrarFinalQueueProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        const AppSnackbar(
          content: Text('Request rejected. The student can see your reason.'),
        ),
      );
      _reason.clear();
      // Let AccountScaffold finish unlocking back navigation before popping.
      setState(() => _busy = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.canPop() ? context.pop(true) : context.go(_backFallback);
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = userMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AccountScaffold(
    title: 'Reject request',
    alwaysShowBack: true,
    backFallback: _backFallback,
    showSignOut: false,
    busy: _busy || _confirming,
    hasUnsavedChanges: () => _reason.text.isNotEmpty,
    child: Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: AppTheme.screenPadding,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: ref
                .watch(registrarRequestProvider(_target))
                .when(
                  loading: () =>
                      const LoadingSkeleton(label: 'Loading request'),
                  error: (error, _) => Column(
                    children: [
                      InlineMessage(userMessage(error), isError: true),
                      SecondaryButton(
                        label: 'Retry',
                        onPressed: () =>
                            ref.invalidate(registrarRequestProvider(_target)),
                      ),
                    ],
                  ),
                  data: (request) => request == null
                      ? const EmptyState(
                          title: 'Request no longer awaiting this review',
                          message: 'Go back and refresh the request list.',
                        )
                      : Form(
                          key: _form,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SectionHeader(
                                title: 'Reason for rejection',
                                subtitle:
                                    '${request.name} · ${request.studentId}',
                              ),
                              const SizedBox(height: 12),
                              Text(
                                '${request.program}\n${request.term}',
                                style: AppTheme.requestProgram,
                              ),
                              const SizedBox(height: 24),
                              AppTextField(
                                key: _reasonKey,
                                label: 'Reason shown to the student',
                                controller: _reason,
                                enabled: !_busy && !_confirming,
                                maxLength: 2000,
                                maxLines: 5,
                                keyboardType: TextInputType.multiline,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                validator: (value) =>
                                    (value ?? '').trim().isEmpty
                                    ? 'Enter a reason so the student knows what to correct.'
                                    : null,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Explain what needs to be corrected before the student resubmits.',
                                style: AppTheme.requestProgram,
                              ),
                              if (_error != null)
                                InlineMessage(_error!, isError: true),
                              const SizedBox(height: 24),
                              PrimaryButton(
                                label: _busy
                                    ? 'Rejecting...'
                                    : _error != null
                                    ? 'Retry rejection'
                                    : 'Reject request',
                                isLoading: _busy,
                                icon: Icons.close,
                                onPressed: _confirming
                                    ? null
                                    : () => _submit(request),
                              ),
                            ],
                          ),
                        ),
                ),
          ),
        ),
      ],
    ),
  );
}
