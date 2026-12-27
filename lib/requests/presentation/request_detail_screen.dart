import '../../core/widgets/approval_pin_sheet.dart';
import 'release_section.dart';
import '../../deficiencies/deficiency_section.dart';
import '../../deficiencies/deficiency_provider.dart';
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
import '../../core/widgets/secondary_button.dart';
import '../../registrar/data/registrar_repository.dart';
import '../../student/domain/student_clearance.dart';
import '../data/request_list_repository.dart';
import 'request_list_data.dart';
import '../data/request_detail_repository.dart';
import 'request_details_content.dart';
import 'void_request_form.dart';
import '../../analytics/data/analytics_repository.dart';

class RequestDetailTarget {
  const RequestDetailTarget(this.row, this.kind);
  final RequestListRow row;
  final RequestListKind kind;
}

class RequestDetailScreen extends ConsumerStatefulWidget {
  const RequestDetailScreen({
    super.key,
    this.target,
    this.requestId,
    this.onClosed,
  });
  final VoidCallback? onClosed;
  final RequestDetailTarget? target;
  final String? requestId;
  @override
  ConsumerState<RequestDetailScreen> createState() =>
      _RequestDetailScreenState();
}

class _RequestDetailScreenState extends ConsumerState<RequestDetailScreen> {
  bool _busy = false, _saving = false;
  String? _error;
  String get _reference => _details['reference_code'] as String;
  Map<String, dynamic> get _details =>
      ref.read(requestDetailProvider(_id)).asData!.value!;
  String get _status => _details['status'] as String;
  String get _id => widget.requestId ?? widget.target!.row.data['id'] as String;
  ({String id, String status, int? step}) get _review => (
    id: _id,
    status: _status,
    step: (_details['current_step_order'] as num?)?.toInt(),
  );

  void _invalidate() {
    ref.invalidate(analyticsDataProvider);
    ref.invalidate(analyticsTermsProvider);
    ref.invalidate(registrarQueueProvider);
    ref.invalidate(registrarFinalQueueProvider);
    ref.invalidate(requestListProvider);
    ref.invalidate(executiveRequestsProvider);
    ref.invalidate(registrarRequestProvider);
    ref.invalidate(deficiencyProvider(_id));
    ref.invalidate(requestDetailProvider(_id));
  }

  Future<void> _voidRequest() async {
    if (_busy) return;
    final current = Map<String, dynamic>.from(_details);
    setState(() => _busy = true);
    final saved = await showAppBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => VoidRequestForm(data: current),
    );
    if (!mounted) return;
    _invalidate();
    if (saved == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const AppSnackbar(
          content: Text('Request voided. History has been kept.'),
        ),
      );
      _close();
    } else {
      setState(() => _busy = false);
    }
  }

  void _close() {
    setState(() {
      _busy = false;
      _saving = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.onClosed != null) {
        widget.onClosed!();
        return;
      }
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(
          '${ref.read(authControllerProvider).profile!.role.homePath}/requests',
        );
      }
    });
  }

  Future<void> _act({bool complete = false, bool reject = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final accepted = await showAppConfirmDialog(
      context,
      title: reject
          ? 'Reject request?'
          : complete
          ? 'Complete clearance?'
          : 'Verify request?',
      message: reject
          ? 'Open the rejection form for $_reference? You will enter a reason and confirm before rejecting.'
          : complete
          ? 'Confirm $_reference? This marks the clearance as completed and records its completion date.'
          : 'Verify $_reference and send it to the first signatory?',
      confirmLabel: reject
          ? 'Continue'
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
      final result = await showApprovalPinSheet(
        context,
        ref,
        requestId: _id,
        action: complete ? 'confirm' : 'verify',
        rpc: complete
            ? 'confirm_clearance_completion'
            : 'review_submitted_clearance_request',
        params: {'p_request_id': _id, if (!complete) 'p_action': 'verify'},
      );
      if (result == null) {
        if (mounted) {
          setState(() {
            _busy = false;
            _saving = false;
          });
        }
        return;
      }
      final message = complete
          ? 'Clearance completed - ${displayDate(result['completed_at'] as String?)}'
          : 'Request verified. Sent to the first signatory.';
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
        final current = await ref.read(requestDetailProvider(_id).future);
        if (mounted &&
            (current == null ||
                ![
                  'submitted',
                  'awaiting_final_confirmation',
                ].contains(current['status']))) {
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

  @override
  Widget build(BuildContext context) {
    final registrar =
        ref.watch(authControllerProvider).profile?.role == StaffRole.registrar;
    final hasRequest =
        widget.target != null || widget.requestId?.isNotEmpty == true;
    final details = !hasRequest ? null : ref.watch(requestDetailProvider(_id));
    final data = details?.asData?.value;
    final status = data?['status'];
    final verify = status == 'submitted';
    final complete = status == 'awaiting_final_confirmation';
    final canAct =
        registrar &&
        data != null &&
        details?.isLoading == false &&
        details?.hasError == false &&
        (verify || complete);
    return AccountScaffold(
      embedded: widget.onClosed != null,
      title: 'Request details',
      actions: [
        if (data != null &&
            status != 'voided' &&
            !details!.isLoading &&
            [
              StaffRole.admin,
              StaffRole.registrar,
            ].contains(ref.watch(authControllerProvider).profile?.role))
          PopupMenuButton<String>(
            tooltip: 'Request actions',
            enabled: !_busy,
            onSelected: (_) => _voidRequest(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'void', child: Text('Void request')),
            ],
          ),
      ],
      alwaysShowBack: true,
      showSignOut: false,
      busy: _busy,
      backFallback:
          '${ref.watch(authControllerProvider).profile?.role.homePath ?? ''}/requests',
      bottomBar: !canAct
          ? null
          : BottomActionBar(
              padding: widget.onClosed != null
                  ? AppTheme.desktopDetailPadding
                  : AppTheme.screenPadding,
              child: Row(
                children: [
                  Expanded(
                    child: SecondaryButton(
                      label: 'Reject',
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
      child: !hasRequest
          ? const EmptyState(title: 'Open a request from the request list')
          : RefreshIndicator(
              onRefresh: () async {
                if (_busy) return;
                ref.invalidate(deficiencyProvider(_id));
                ref.invalidate(requestDetailProvider(_id));
                try {
                  await ref.read(requestDetailProvider(_id).future);
                } catch (_) {
                  /* The provider renders the error and Retry action. */
                }
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: widget.onClosed != null
                    ? AppTheme.desktopDetailPadding
                    : AppTheme.screenPadding,
                children: [
                  if (_error != null) InlineMessage(_error!, isError: true),
                  details!.when(
                    skipLoadingOnRefresh: false,
                    loading: () =>
                        const LoadingSkeleton(label: 'Loading request details'),
                    error: (error, _) => Column(
                      children: [
                        InlineMessage(userMessage(error), isError: true),
                        SecondaryButton(
                          label: 'Retry',
                          onPressed: () =>
                              ref.invalidate(requestDetailProvider(_id)),
                        ),
                      ],
                    ),
                    data: (data) => data == null
                        ? const EmptyState(
                            title: 'Request unavailable',
                            message: 'Go back and refresh the list.',
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              RequestDetailsContent(data: data),
                              if (data['status'] == 'completed')
                                ReleaseSection(requestId: _id, enabled: !_busy),
                              ...[
                                const SizedBox(height: 24),
                                DeficiencySection(
                                  requestId: _id,
                                  status: data['status'] as String,
                                  enabled: !_busy,
                                ),
                              ],
                            ],
                          ),
                  ),
                ],
              ),
            ),
    );
  }
}
