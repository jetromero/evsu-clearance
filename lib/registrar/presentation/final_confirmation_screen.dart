import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_confirm_dialog.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/loading_skeleton.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/reference_code_row.dart';
import '../../core/widgets/secondary_button.dart';
import '../../core/widgets/section_header.dart';
import '../../core/widgets/status_badge.dart';
import '../../student/domain/student_clearance.dart';
import '../data/registrar_repository.dart';

class FinalConfirmationScreen extends ConsumerStatefulWidget {
  const FinalConfirmationScreen({super.key, this.isRoleTab = false});
  final bool isRoleTab;
  @override
  ConsumerState<FinalConfirmationScreen> createState() =>
      _FinalConfirmationScreenState();
}

class _FinalConfirmationScreenState
    extends ConsumerState<FinalConfirmationScreen> {
  int _page = 0;
  String? _busyId, _error;
  bool _saving = false;

  Future<void> _refresh() async {
    ref.invalidate(registrarFinalQueueProvider);
    try {
      await ref.read(registrarFinalQueueProvider(_page).future);
    } catch (_) {
      /* The list shows a friendly error and Retry action. */
    }
  }

  Future<void> _confirm(FinalConfirmationRequest request) async {
    if (_busyId != null) return;
    // Reserve the action before opening the dialog to block duplicate dialogs.
    setState(() => _busyId = request.id);
    final accepted = await showAppConfirmDialog(
      context,
      title: 'Complete clearance?',
      message:
          'Confirm ${request.reference}? This marks the clearance as completed and records its completion date.',
      confirmLabel: 'Confirm',
    );
    if (!mounted) return;
    if (!accepted) {
      setState(() => _busyId = null);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final completedAt = await ref
          .read(registrarFinalRepositoryProvider)
          .confirm(request.id);
      if (!mounted) return;
      setState(() => _page = 0);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Clearance completed · ${displayDate(completedAt)}'),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = userMessage(error));
    } finally {
      if (mounted) {
        // Also reload after a lost response: completion may have been saved.
        // Keep actions disabled until the current server state has loaded.
        await _refresh();
        if (mounted) {
          setState(() {
            _busyId = null;
            _saving = false;
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final requests = ref.watch(registrarFinalQueueProvider(_page));
    return AccountScaffold(
      title: 'Final confirmation',
      isRoleTab: widget.isRoleTab,
      alwaysShowBack: true,
      backFallback: '/registrar',
      busy: _busyId != null,
      child: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: _busyId == null ? _refresh : () async {},
              child: ListView(
                padding: AppTheme.screenPadding,
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const SectionHeader(
                    title: 'Ready to complete',
                    subtitle:
                        'Every signatory has approved these requests. Confirm each clearance to complete it for the student.',
                  ),
                  const SizedBox(height: 24),
                  if (_error != null) ...[
                    InlineMessage(_error!, isError: true),
                    SecondaryButton(
                      label: 'Refresh requests',
                      onPressed: _busyId == null ? _refresh : null,
                    ),
                    const SizedBox(height: 12),
                  ],
                  requests.when(
                    skipLoadingOnRefresh: false,
                    loading: () => const LoadingSkeleton(
                      label: 'Loading requests for final confirmation',
                    ),
                    error: (error, _) => Column(
                      children: [
                        InlineMessage(userMessage(error), isError: true),
                        SecondaryButton(
                          label: 'Retry',
                          onPressed: _busyId == null ? _refresh : null,
                        ),
                      ],
                    ),
                    data: (items) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (items.isEmpty)
                          const EmptyState(
                            title: 'No requests ready to complete',
                            message:
                                'Requests will appear after every signatory has approved. Pull down to refresh.',
                            icon: Icons.task_alt,
                          ),
                        for (final request in items) ...[
                          AppCard(
                            title: request.name,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Align(
                                  alignment: Alignment.centerLeft,
                                  child: StatusBadge(
                                    status: ClearanceStatus.approved,
                                    label: 'All signatories approved',
                                  ),
                                ),
                                const SizedBox(height: 12),
                                ReferenceCodeRow(code: request.reference),
                                const SizedBox(height: 12),
                                Text('Student ID: ${request.studentId}'),
                                Text(
                                  request.program,
                                  style: AppTheme.requestProgram,
                                ),
                                Text(request.term, style: AppTheme.requestTerm),
                                Text(
                                  request.kind,
                                  style: AppTheme.requestProgram,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  '${request.approvalCount} signatories approved',
                                  style: AppTheme.requestProgram,
                                ),
                                Text(
                                  'Ready ${request.readyDate}',
                                  style: AppTheme.requestTerm,
                                ),
                                const SizedBox(height: 16),
                                SecondaryButton(
                                  label: 'Reject',
                                  icon: Icons.close,
                                  onPressed: _busyId != null
                                      ? null
                                      : () async {
                                          await context.push<bool>(
                                            '/registrar/reject/${request.id}?status=awaiting_final_confirmation',
                                          );
                                          if (mounted) await _refresh();
                                        },
                                ),
                                const SizedBox(height: 8),
                                PrimaryButton(
                                  label: _saving && _busyId == request.id
                                      ? 'Confirming...'
                                      : 'Confirm',
                                  icon: Icons.check_circle_outline,
                                  isLoading: _saving && _busyId == request.id,
                                  onPressed: _busyId == null
                                      ? () => _confirm(request)
                                      : null,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        if (_page > 0 || items.length == registrarPageSize)
                          Row(
                            children: [
                              Expanded(
                                child: TextButton(
                                  onPressed: _page == 0 || _busyId != null
                                      ? null
                                      : () => setState(() => _page--),
                                  child: const Text('Previous'),
                                ),
                              ),
                              Text('Page ${_page + 1}'),
                              Expanded(
                                child: TextButton(
                                  onPressed:
                                      items.length < registrarPageSize ||
                                          _busyId != null
                                      ? null
                                      : () => setState(() => _page++),
                                  child: const Text('Next'),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
