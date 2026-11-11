import '../../core/widgets/design_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/domain/staff_profile.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/app_confirm_dialog.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/loading_skeleton.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/reference_code_row.dart';
import '../../core/widgets/secondary_button.dart';
import '../../core/widgets/section_header.dart';
import '../../core/widgets/status_badge.dart';
import '../../registrar/data/registrar_repository.dart';
import '../../student/domain/student_clearance.dart';
import '../data/request_list_repository.dart';
import 'request_list_data.dart';
import 'request_row.dart';

class RequestDetailTarget {
  const RequestDetailTarget(this.row, this.kind);
  final RequestListRow row;
  final RequestListKind kind;
}

class RequestDetailScreen extends ConsumerStatefulWidget {
  const RequestDetailScreen({super.key, required this.target});
  final RequestDetailTarget? target;
  @override
  ConsumerState<RequestDetailScreen> createState() =>
      _RequestDetailScreenState();
}

class _RequestDetailScreenState extends ConsumerState<RequestDetailScreen> {
  bool _busy = false, _saving = false;
  String? _error;
  RequestListRow get _row => widget.target!.row;
  String get _status => _row.data['status'] as String;
  String get _id => _row.data['id'] as String;
  ({String id, String status, int? step}) get _review => (
    id: _id,
    status: _status,
    step: (_row.data['current_step_order'] as num?)?.toInt(),
  );

  void _invalidate() {
    ref.invalidate(registrarQueueProvider);
    ref.invalidate(registrarFinalQueueProvider);
    ref.invalidate(requestListProvider);
    ref.invalidate(executiveRequestsProvider);
    ref.invalidate(registrarRequestProvider(_review));
  }

  void _close() {
    setState(() {
      _busy = false;
      _saving = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.pop();
    });
  }

  Future<void> _act({bool complete = false, bool reject = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final accepted = await showAppConfirmDialog(
      context,
      title: reject
          ? 'Review rejection?'
          : complete
          ? 'Complete clearance?'
          : 'Verify request?',
      message: reject
          ? 'Open the rejection form for ${_row.reference}? You will enter a reason and confirm before rejecting.'
          : complete
          ? 'Confirm ${_row.reference}? This marks the clearance as completed and records its completion date.'
          : 'Verify ${_row.reference} and send it to the first signatory?',
      confirmLabel: reject
          ? 'Review rejection'
          : complete
          ? 'Confirm'
          : 'Verify',
      destructive: reject,
    );
    if (!mounted) return;
    if (!accepted) {
      setState(() => _busy = false);
      return;
    }
    if (reject) {
      final query = Uri(
        queryParameters: {
          'status': _status,
          if (_review.step != null) 'step': '${_review.step}',
        },
      ).query;
      final changed = await context.push<bool>('/registrar/reject/$_id?$query');
      if (!mounted) return;
      _invalidate();
      if (changed == true) {
        _close();
      } else {
        setState(() => _busy = false);
      }
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final message = complete
          ? 'Clearance completed · ${displayDate(await ref.read(registrarFinalRepositoryProvider).confirm(_id))}'
          : await _verify();
      if (!mounted) return;
      _invalidate();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(AppSnackbar(content: Text(message)));
      _close();
    } catch (error) {
      if (!mounted) return;
      _invalidate();
      // Reload after an uncertain network outcome before allowing another action.
      try {
        final current = await ref.read(
          registrarRequestProvider(_review).future,
        );
        if (mounted && current == null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(AppSnackbar(content: Text(userMessage(error))));
          _close();
          return;
        }
      } catch (_) {}
      if (mounted) {
        setState(() {
          _error = userMessage(error);
          _busy = false;
          _saving = false;
        });
      }
    }
  }

  Future<String> _verify() async {
    await ref.read(registrarRepositoryProvider).verify(_id);
    return 'Request verified. Sent to the first signatory.';
  }

  @override
  Widget build(BuildContext context) {
    final registrar =
        ref.watch(authControllerProvider).profile?.role == StaffRole.registrar;
    final target = widget.target;
    final reviewable =
        target != null &&
        registrar &&
        [
          'submitted',
          'in_progress',
          'awaiting_final_confirmation',
        ].contains(_status);
    final review = reviewable
        ? ref.watch(registrarRequestProvider(_review))
        : null;
    final details = review?.asData?.value?.data ?? target?.row.data;
    final canAct = reviewable && review?.asData?.value != null;
    final verify = target?.kind == RequestListKind.verify;
    final complete = target?.kind == RequestListKind.confirm;
    return AccountScaffold(
      title: 'Request details',
      alwaysShowBack: true,
      showSignOut: false,
      busy: _busy,
      backFallback:
          '${ref.watch(authControllerProvider).profile?.role.homePath ?? ''}/requests',
      bottomBar: !canAct
          ? null
          : BottomActionBar(
              child: Row(
                children: [
                  Expanded(
                    child: SecondaryButton(
                      label: verify || complete ? 'Reject' : 'Review rejection',
                      outlined: true,
                      icon: Icons.close,
                      onPressed: _busy ? null : () => _act(reject: true),
                    ),
                  ),
                  if (verify || complete) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: PrimaryButton(
                        label: _saving
                            ? complete
                                  ? 'Confirming...'
                                  : 'Verifying...'
                            : complete
                            ? 'Confirm'
                            : 'Verify',
                        isLoading: _saving,
                        icon: Icons.check,
                        onPressed: _busy
                            ? null
                            : () => _act(complete: complete),
                      ),
                    ),
                  ],
                ],
              ),
            ),
      child: target == null
          ? const EmptyState(title: 'Open a request from the request list')
          : ListView(
              padding: AppTheme.screenPadding,
              children: [
                SectionHeader(title: _row.name, subtitle: _row.program),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: StatusBadge(
                    status: RequestRow.statusVisual(_status),
                    label: _row.status,
                  ),
                ),
                const SizedBox(height: 12),
                ReferenceCodeRow(code: _row.reference),
                const SizedBox(height: 24),
                Text('Student ID: ${_row.data['student_id']}'),
                if (details?['academic_terms'] != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: BadgePill(
                      label:
                          (details!['academic_terms'] as Map)['name'] as String,
                    ),
                  ),
                if (details?['birthdate'] != null)
                  Text(
                    'Birthdate: ${displayDate(details!['birthdate'] as String)}',
                  ),
                if (details?['email'] != null)
                  Text(details!['email'] as String),
                if (details?['student_type_code'] != null)
                  Text(
                    RegistrarRequest(details!).kind,
                    style: AppTheme.requestProgram,
                  ),
                Text(
                  'Submitted ${displayDate(_row.data['submitted_at'] as String?)}',
                  style: AppTheme.requestTerm,
                ),
                if (_row.data['approval_count'] != null)
                  Text('${_row.data['approval_count']} signatories approved'),
                if (_row.data['ready_at'] != null)
                  Text(
                    'Ready ${displayDate(_row.data['ready_at'] as String)}',
                    style: AppTheme.requestTerm,
                  ),
                if (_row.data['completed_at'] != null)
                  Text(
                    'Completed ${displayDate(_row.data['completed_at'] as String)}',
                    style: AppTheme.requestTerm,
                  ),
                if (review != null)
                  review.when(
                    skipLoadingOnRefresh: false,
                    loading: () =>
                        const LoadingSkeleton(label: 'Loading review details'),
                    error: (error, _) => Column(
                      children: [
                        InlineMessage(userMessage(error), isError: true),
                        SecondaryButton(
                          label: 'Retry',
                          onPressed: () =>
                              ref.invalidate(registrarRequestProvider(_review)),
                        ),
                      ],
                    ),
                    data: (request) => request == null
                        ? const InlineMessage(
                            'This request is no longer awaiting this review. Go back and refresh the list.',
                          )
                        : const SizedBox.shrink(),
                  ),
                if (_error != null) InlineMessage(_error!, isError: true),
              ],
            ),
    );
  }
}
