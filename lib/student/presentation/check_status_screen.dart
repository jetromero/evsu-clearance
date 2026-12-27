import '../../requests/presentation/completed_claim_section.dart';
import '../../core/widgets/comment_row.dart';
import '../../core/widgets/hold_banner.dart';
import '../../core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/form_validation.dart';
import 'email_verification.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/loading_skeleton.dart';
import '../../core/widgets/section_header.dart';
import '../data/student_repository.dart';
import '../domain/student_clearance.dart';
import 'request_timeline.dart';
import '../../requests/presentation/attachments_section.dart';

class CheckStatusScreen extends ConsumerStatefulWidget {
  const CheckStatusScreen({super.key});
  @override
  ConsumerState<CheckStatusScreen> createState() => _CheckStatusScreenState();
}

class _CheckStatusScreenState extends ConsumerState<CheckStatusScreen> {
  final _form = GlobalKey<FormState>();
  final _reference = TextEditingController();

  List<StudentRequest>? _requests;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  void _clearResults({bool changedCredentials = true}) {
    setState(() {
      _requests = null;
      _error = null;
    });
  }

  Future<void> _lookup() async {
    if (_busy) return;
    AppHaptics.lightImpact();
    // Clear earlier private results even when the next credentials are invalid.
    _clearResults(changedCredentials: false);
    if (!validateAppForm(_form)) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final requests = await ref
          .read(studentRepositoryProvider)
          .checkStatus(_reference.text);
      if (mounted) setState(() => _requests = requests);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is AppException
              ? error.message
              : 'Could not load your status. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AccountScaffold(
    title: 'Check Status',
    showTitle: false,
    alwaysShowBack: true,
    busy: _busy,
    showSignOut: false,
    child: Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              // No background lookups, credential persistence, or extra API calls.
              if (_reference.text.trim().isNotEmpty) {
                await _lookup();
              }
            },
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: AppTheme.screenPadding,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SectionHeader(title: 'Find your clearance'),
                          const SizedBox(height: 12),
                          Form(
                            key: _form,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Text(
                                  'Enter your reference number to see your clearance status.',
                                ),
                                const SizedBox(height: 24),
                                AppTextField(
                                  controller: _reference,
                                  enabled: !_busy,
                                  maxLength: 40,
                                  autocorrect: false,
                                  textCapitalization:
                                      TextCapitalization.characters,
                                  label: 'Reference number',
                                  validator: (value) =>
                                      (value?.trim().isEmpty ?? true)
                                      ? 'Enter your reference number.'
                                      : null,
                                  onChanged: (_) => _clearResults(),
                                ),
                                const SizedBox(height: 12),
                                PrimaryButton(
                                  label: _busy ? 'Checking...' : 'Check Status',
                                  isLoading: _busy,
                                  icon: Icons.fact_check_outlined,
                                  onPressed: _busy ? null : _lookup,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => showDialog<void>(
                                context: context,
                                builder: (_) => const FindReferencesDialog(),
                              ),
                        child: const Text('Find my reference number'),
                      ),
                      if (_busy)
                        const Padding(
                          padding: EdgeInsets.only(top: 24),
                          child: LoadingSkeleton(
                            label: 'Loading clearance status',
                            cards: 1,
                          ),
                        ),
                      if (_error != null) ...[
                        InlineMessage(_error!, isError: true),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: _busy ? null : _lookup,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Retry'),
                          ),
                        ),
                      ],
                      if (_requests?.isEmpty ?? false)
                        const Padding(
                          padding: EdgeInsets.only(top: 24),
                          child: EmptyState(
                            title: 'No matching requests found.',
                            message:
                                'Check your reference number or try again later.',
                            icon: Icons.search_off_outlined,
                          ),
                        ),
                      if (_requests?.isNotEmpty ?? false) ...[
                        const SizedBox(height: 12),
                        if (_requests!.any(
                          (request) => const {
                            'submitted',
                            'in_progress',
                            'awaiting_final_confirmation',
                          }.contains(request.status),
                        ))
                          const InlineMessage(
                            'Only one active request is allowed per student per academic term. Track your existing request below.',
                          ),
                        const InlineMessage(
                          'Status is shown as of your last check. Pull down or tap Check Status to refresh. Close this screen when finished on a shared phone.',
                        ),
                        for (final request in _requests!) ...[
                          RequestTimeline(
                            request: request,
                            onResubmit: request.status == 'rejected'
                                ? () async {
                                    await context.push<bool>(
                                      '/student/resubmit',
                                      extra: StudentResubmission(request),
                                    );
                                    if (mounted) await _lookup();
                                  }
                                : null,
                          ),
                          const SizedBox(height: 24),
                          if ((request.data['comments'] as List? ?? [])
                                  .isNotEmpty ||
                              (request.data['holds'] as List? ?? [])
                                  .isNotEmpty) ...[
                            const SectionHeader(
                              title: 'Comments and holds',
                              compact: true,
                            ),
                            for (final comment
                                in (request.data['comments'] as List? ?? []))
                              if (!(request.data['holds'] as List? ?? []).any(
                                (h) => h['comment_id'] == comment['id'],
                              ))
                                CommentRow(
                                  data: Map<String, dynamic>.from(
                                    comment as Map,
                                  ),
                                ),
                            for (final hold
                                in (request.data['holds'] as List? ?? [])) ...[
                              const SizedBox(height: 12),
                              HoldBanner(
                                data: Map<String, dynamic>.from(hold as Map),
                                body:
                                    (request.data['comments'] as List? ?? [])
                                            .where(
                                              (c) =>
                                                  c['id'] == hold['comment_id'],
                                            )
                                            .firstOrNull?['body']
                                        as String?,
                              ),
                            ],
                            const SizedBox(height: 24),
                          ],
                          if (request.status == 'completed') ...[
                            CompletedClaimSection(
                              key: ValueKey('claim-${request.reference}'),
                              reference: request.reference,
                              canAdd:
                                  request.data['can_add_completed_comment'] ==
                                  true,
                              comments:
                                  request.data['completed_comments'] as List? ??
                                  [],
                            ),
                            const SizedBox(height: 24),
                          ],
                          AttachmentsSection(
                            key: ValueKey(request.reference),
                            reference: request.reference,
                            canModify: const {
                              'submitted',
                              'in_progress',
                              'awaiting_final_confirmation',
                              'rejected',
                            }.contains(request.status),
                          ),
                          const SizedBox(height: 24),
                        ],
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
