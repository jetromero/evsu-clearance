import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/loading_skeleton.dart';
import '../../core/widgets/offline_banner.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/reference_code_row.dart';
import '../../core/widgets/secondary_button.dart';
import '../../core/widgets/section_header.dart';
import '../../core/widgets/status_badge.dart';
import '../data/registrar_repository.dart';

class RegistrarHomeScreen extends ConsumerStatefulWidget {
  const RegistrarHomeScreen({super.key});
  @override
  ConsumerState<RegistrarHomeScreen> createState() =>
      _RegistrarHomeScreenState();
}

class _RegistrarHomeScreenState extends ConsumerState<RegistrarHomeScreen> {
  int _page = 0;
  String? _busyId, _error;

  Future<void> _refresh() async {
    ref.invalidate(registrarQueueProvider);
    try {
      await ref.read(registrarQueueProvider(_page).future);
    } catch (_) {
      /* The list displays the error and Retry action. */
    }
  }

  Future<void> _verify(RegistrarRequest request) async {
    if (_busyId != null) return;
    HapticFeedback.lightImpact();
    setState(() {
      _busyId = request.id;
      _error = null;
    });
    try {
      await ref.read(registrarRepositoryProvider).verify(request.id);
      if (!mounted) return;
      setState(() => _page = 0);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Request verified. Sent to the first signatory.'),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = userMessage(error));
    } finally {
      if (mounted) {
        setState(() => _busyId = null);
        // Refresh uncertain network outcomes before another action.
        await _refresh();
      }
    }
  }

  Future<void> _reject(RegistrarRequest request) async {
    final changed = await context.push<bool>('/registrar/reject/${request.id}');
    if (mounted && changed == true) {
      setState(() {
        _page = 0;
        _error = null;
      });
      await _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final requests = ref.watch(registrarQueueProvider(_page));
    return AccountScaffold(
      title: 'Registrar home',
      busy: _busyId != null,
      child: Column(
        children: [
          const OfflineBanner(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _busyId == null ? _refresh : () async {},
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: AppTheme.screenPadding,
                children: [
                  SecondaryButton(
                    label: 'Executive analytics',
                    icon: Icons.bar_chart,
                    onPressed: _busyId != null
                        ? null
                        : () => context.push('/analytics'),
                  ),
                  const SizedBox(height: 12),
                  SecondaryButton(
                    label: 'Request lists & CSV',
                    icon: Icons.list_alt_outlined,
                    onPressed: _busyId != null
                        ? null
                        : () => context.push('/requests'),
                  ),
                  const SizedBox(height: 12),
                  SecondaryButton(
                    label: 'Final confirmation',
                    icon: Icons.task_alt,
                    onPressed: _busyId != null
                        ? null
                        : () => context.push('/registrar/final'),
                  ),
                  const SizedBox(height: 24),
                  const SectionHeader(
                    title: 'Verify requests',
                    subtitle:
                        'Check each student’s details before sending their request to the signatories. Oldest requests appear first.',
                  ),
                  const SizedBox(height: 24),
                  if (_error != null) ...[
                    InlineMessage(_error!, isError: true),
                    SecondaryButton(
                      label: 'Retry loading requests',
                      onPressed: _refresh,
                    ),
                    const SizedBox(height: 12),
                  ],
                  requests.when(
                    skipLoadingOnRefresh: false,
                    loading: () => const LoadingSkeleton(
                      label: 'Loading submitted requests',
                    ),
                    error: (error, _) => Column(
                      children: [
                        InlineMessage(userMessage(error), isError: true),
                        SecondaryButton(label: 'Retry', onPressed: _refresh),
                      ],
                    ),
                    data: (items) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (items.isEmpty)
                          const EmptyState(
                            title: 'No requests to verify',
                            message:
                                'New submissions and requests resubmitted for verification will appear here. Pull down to refresh.',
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
                                    status: ClearanceStatus.pending,
                                    label: 'Awaiting verification',
                                  ),
                                ),
                                const SizedBox(height: 12),
                                ReferenceCodeRow(code: request.reference),
                                const SizedBox(height: 12),
                                Text('Student ID: ${request.studentId}'),
                                Text('Birthdate: ${request.birthdate}'),
                                Text(request.email),
                                const SizedBox(height: 12),
                                Text(
                                  request.program,
                                  style: AppTheme.requestProgram,
                                ),
                                Text(request.term, style: AppTheme.requestTerm),
                                Text(
                                  request.kind,
                                  style: AppTheme.requestProgram,
                                ),
                                Text(
                                  'Submitted ${request.submitted}',
                                  style: AppTheme.requestTerm,
                                ),
                                const SizedBox(height: 16),
                                Row(
                                  children: [
                                    Expanded(
                                      child: SecondaryButton(
                                        label: 'Reject',
                                        icon: Icons.close,
                                        onPressed: _busyId != null
                                            ? null
                                            : () => _reject(request),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: PrimaryButton(
                                        label: _busyId == request.id
                                            ? 'Verifying...'
                                            : 'Verify',
                                        isLoading: _busyId == request.id,
                                        icon: Icons.check,
                                        onPressed: _busyId != null
                                            ? null
                                            : () => _verify(request),
                                      ),
                                    ),
                                  ],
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
