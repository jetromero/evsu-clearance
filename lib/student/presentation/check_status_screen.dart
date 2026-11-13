import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/form_validation.dart';
import '../../core/notifications/notification_service.dart';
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
import 'student_fields.dart';

class CheckStatusScreen extends ConsumerStatefulWidget {
  const CheckStatusScreen({super.key});
  @override
  ConsumerState<CheckStatusScreen> createState() => _CheckStatusScreenState();
}

class _CheckStatusScreenState extends ConsumerState<CheckStatusScreen> {
  final _form = GlobalKey<FormState>();
  final _studentId = TextEditingController();
  DateTime? _birthdate;
  List<StudentRequest>? _requests;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    NotificationService.instance.clearStudentCredentials();
    _studentId.dispose();
    super.dispose();
  }

  void _clearResults({bool changedCredentials = true}) {
    if (changedCredentials) {
      NotificationService.instance.clearStudentCredentials();
    }
    setState(() {
      _requests = null;
      _error = null;
    });
  }

  Future<void> _lookup() async {
    if (_busy) return;
    HapticFeedback.lightImpact();
    // Clear earlier private results even when the next credentials are invalid.
    _clearResults(changedCredentials: false);
    if (!validateAppForm(_form)) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final requests = await ref
          .read(studentRepositoryProvider)
          .checkStatus(_studentId.text, _birthdate!);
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
    hasUnsavedChanges: () => _studentId.text.isNotEmpty || _birthdate != null,
    showSignOut: false,
    child: Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              // No background lookups, credential persistence, or extra API calls.
              if (validateStudentId(_studentId.text) == null &&
                  _birthdate != null) {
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
                                  'Enter your Student ID and birthdate to see your requests, including completed clearances.',
                                ),
                                const SizedBox(height: 24),
                                AppTextField(
                                  controller: _studentId,
                                  enabled: !_busy,
                                  maxLength: 40,
                                  autocorrect: false,
                                  textCapitalization:
                                      TextCapitalization.characters,
                                  label: 'Student ID',
                                  validator: validateStudentId,
                                  onChanged: (_) => _clearResults(),
                                ),
                                const SizedBox(height: 12),
                                BirthdateField(
                                  value: _birthdate,
                                  enabled: !_busy,
                                  onChanged: (date) {
                                    _clearResults();
                                    setState(() => _birthdate = date);
                                  },
                                ),
                                const SizedBox(height: 24),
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
                            message: 'Check your Student ID and birthdate.',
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
                                      extra: StudentResubmission(
                                        request,
                                        _studentId.text,
                                        _birthdate!,
                                      ),
                                    );
                                    if (mounted) await _lookup();
                                  }
                                : null,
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
