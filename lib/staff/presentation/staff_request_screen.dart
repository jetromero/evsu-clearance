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
import '../../core/widgets/offline_banner.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/reference_code_row.dart';
import '../../core/widgets/secondary_button.dart';
import '../../core/widgets/section_header.dart';
import '../../core/widgets/status_badge.dart';
import '../../student/domain/student_clearance.dart';
import '../data/staff_repository.dart';

class StaffRequestScreen extends ConsumerStatefulWidget {
  const StaffRequestScreen({super.key, required this.requestId});
  final String requestId;
  @override
  ConsumerState<StaffRequestScreen> createState() => _StaffRequestScreenState();
}

class _StaffRequestScreenState extends ConsumerState<StaffRequestScreen> {
  final _form = GlobalKey<FormState>();
  final _remarks = TextEditingController();
  final _remarksKey = GlobalKey();
  bool _busy = false, _confirming = false, _rejecting = false;
  String? _error;

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_busy || _confirming) return;
    ref.invalidate(staffRequestProvider(widget.requestId));
    try {
      await ref.read(staffRequestProvider(widget.requestId).future);
    } catch (_) {
      /* Retain typed remarks and show the load error. */
    }
  }

  Future<void> _decide(StaffRequest request, {required bool approve}) async {
    if (_busy || _confirming) return;
    FocusScope.of(context).unfocus();
    setState(() => _rejecting = !approve);
    if (!_form.currentState!.validate()) {
      Scrollable.ensureVisible(_remarksKey.currentContext!);
      return;
    }
    if (!approve) {
      setState(() => _confirming = true);
      final accepted = await showAppConfirmDialog(
        context,
        title: 'Reject request?',
        message:
            '${request.name} will see your remarks and can correct their request before resubmitting to your step.',
        confirmLabel: 'Reject',
        destructive: true,
      );
      if (!mounted) return;
      setState(() => _confirming = false);
      if (!accepted) return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final status = await ref
          .read(staffRepositoryProvider)
          .decide(
            request.id,
            request.currentStep,
            approve: approve,
            remarks: _remarks.text,
          );
      if (!mounted) return;
      ref.invalidate(pendingRequestsProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status == 'awaiting_final_confirmation'
                ? 'Approved. Awaiting Registrar final confirmation.'
                : approve
                ? 'Approved. Sent to the next signatory.'
                : 'Request rejected. The student can see your remarks.',
          ),
        ),
      );
      _remarks.clear();
      setState(() => _busy = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.canPop() ? context.pop(true) : context.go('/staff');
        }
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = userMessage(error));
        // A lost response may mean the decision was saved. Recheck eligibility
        // before allowing a retry; the database also checks the displayed step.
        await _refreshAfterFailure();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshAfterFailure() async {
    ref.invalidate(pendingRequestsProvider);
    ref.invalidate(staffRequestProvider(widget.requestId));
    try {
      await ref.read(staffRequestProvider(widget.requestId).future);
    } catch (_) {
      /* The UI keeps a Retry action and the unsaved remarks. */
    }
  }

  @override
  Widget build(BuildContext context) => AccountScaffold(
    title: 'Review request',
    alwaysShowBack: true,
    backFallback: '/staff',
    showSignOut: false,
    busy: _busy || _confirming,
    hasUnsavedChanges: () => _remarks.text.isNotEmpty,
    child: Column(
      children: [
        const OfflineBanner(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: AppTheme.screenPadding,
              child: ref
                  .watch(staffRequestProvider(widget.requestId))
                  .when(
                    skipLoadingOnRefresh: false,
                    loading: () =>
                        const LoadingSkeleton(label: 'Loading request details'),
                    error: (error, _) => Column(
                      children: [
                        InlineMessage(userMessage(error), isError: true),
                        SecondaryButton(
                          label: 'Retry',
                          onPressed: _busy ? null : _refresh,
                        ),
                      ],
                    ),
                    data: (request) => request == null
                        ? const EmptyState(
                            title: 'Request no longer pending',
                            message:
                                'This request may have been reviewed or reassigned. Go back to your queue for current requests.',
                          )
                        : Form(
                            key: _form,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SectionHeader(
                                  title: request.name,
                                  subtitle: request.program,
                                ),
                                const SizedBox(height: 12),
                                ReferenceCodeRow(code: request.reference),
                                const SizedBox(height: 12),
                                Text('Student ID: ${request.studentId}'),
                                Text(request.term, style: AppTheme.requestTerm),
                                Text(
                                  request.kind,
                                  style: AppTheme.requestProgram,
                                ),
                                Text(
                                  'Submitted ${request.submitted}',
                                  style: AppTheme.requestTerm,
                                ),
                                const SizedBox(height: 24),
                                SectionHeader(
                                  title: 'Your review',
                                  subtitle: request.position,
                                  compact: true,
                                ),
                                const SizedBox(height: 12),
                                const Align(
                                  alignment: Alignment.centerLeft,
                                  child: StatusBadge(
                                    status: ClearanceStatus.pending,
                                    label: 'Pending your decision',
                                  ),
                                ),
                                const SizedBox(height: 12),
                                AppTextField(
                                  key: _remarksKey,
                                  label: 'Remarks',
                                  controller: _remarks,
                                  enabled: !_busy && !_confirming,
                                  maxLength: 2000,
                                  maxLines: 4,
                                  keyboardType: TextInputType.multiline,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  validator: (value) =>
                                      _rejecting && (value ?? '').trim().isEmpty
                                      ? 'Enter a reason so the student knows what to correct.'
                                      : (value ?? '').length > 2000
                                      ? 'Use up to 2000 characters.'
                                      : null,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Optional when approving. Required when rejecting and shown to the student.',
                                  style: AppTheme.requestProgram,
                                ),
                                if (_error != null) ...[
                                  InlineMessage(_error!, isError: true),
                                  SecondaryButton(
                                    label: 'Refresh request',
                                    onPressed: _busy ? null : _refresh,
                                  ),
                                ],
                                const SizedBox(height: 24),
                                if (_busy && _rejecting)
                                  PrimaryButton(
                                    label: 'Rejecting...',
                                    isLoading: true,
                                    onPressed: null,
                                  )
                                else
                                  Row(
                                    children: [
                                      Expanded(
                                        child: SecondaryButton(
                                          label: 'Reject',
                                          icon: Icons.close,
                                          onPressed: _busy || _confirming
                                              ? null
                                              : () => _decide(
                                                  request,
                                                  approve: false,
                                                ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: PrimaryButton(
                                          label: _busy
                                              ? 'Approving...'
                                              : 'Approve',
                                          isLoading: _busy,
                                          icon: Icons.check,
                                          onPressed: _busy || _confirming
                                              ? null
                                              : () => _decide(
                                                  request,
                                                  approve: true,
                                                ),
                                        ),
                                      ),
                                    ],
                                  ),
                                const SizedBox(height: 24),
                                const SectionHeader(
                                  title: 'Signatory sequence',
                                  compact: true,
                                ),
                                const SizedBox(height: 12),
                                for (final step in request.steps) ...[
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          step['position_name'] as String,
                                          style: AppTheme.timelineTitle,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      StatusBadge(
                                        status: stepStatus(
                                          step['status'] as String,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (step['acted_at'] != null)
                                    Text(
                                      displayDate(step['acted_at'] as String),
                                      style: AppTheme.requestTerm,
                                    ),
                                  if ((step['remarks'] as String?)
                                          ?.isNotEmpty ??
                                      false)
                                    Text(
                                      step['remarks'] as String,
                                      style: AppTheme.requestProgram,
                                    ),
                                  const SizedBox(height: 12),
                                ],
                              ],
                            ),
                          ),
                  ),
            ),
          ),
        ),
      ],
    ),
  );
}
