import '../../core/utils/app_haptics.dart';
import '../../core/widgets/design_widgets.dart';
import 'package:flutter/material.dart';
import '../data/request_choices.dart';
import '../../core/widgets/terms_consent_row.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import 'email_verification.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/reference_code_row.dart';
import '../../core/widgets/app_select_field.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/loading_skeleton.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/section_header.dart';
import '../data/student_repository.dart';
import '../domain/student_clearance.dart';
import 'student_fields.dart';

class RequestClearanceScreen extends ConsumerStatefulWidget {
  const RequestClearanceScreen({super.key, this.resubmission});
  final StudentResubmission? resubmission;
  @override
  ConsumerState<RequestClearanceScreen> createState() =>
      _RequestClearanceScreenState();
}

class _RequestClearanceScreenState
    extends ConsumerState<RequestClearanceScreen> {
  final _form = GlobalKey<FormState>();
  final _studentId = TextEditingController();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _other = TextEditingController();
  final _website = TextEditingController();
  String? _verificationToken;
  StudentKind? _kind;
  String? _program, _term, _reason, _destination;
  final _purposeOther = TextEditingController();
  final _documents = <String>{};
  String? _purpose, _acceptedTermsVersion;
  bool _termsAccepted = false;
  bool _consent = false;
  bool _busy = false;
  String? _error, _reference;

  bool get _resubmitting => widget.resubmission != null;

  @override
  void initState() {
    super.initState();
    final saved = widget.resubmission;
    if (saved != null) {
      _program = saved.request.data['program_id'] as String?;
      _kind = StudentKind.values.firstWhere(
        (k) =>
            k.type == saved.request.data['student_type'] &&
            k.category == saved.request.data['undergraduate_category'],
      );
    }
  }

  @override
  void dispose() {
    for (final controller in [
      _studentId,
      _name,
      _email,
      _other,
      _website,
      _purposeOther,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _submit(StudentOptions options) async {
    if (_busy) return;
    final invalid = _form.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      await Scrollable.ensureVisible(invalid.first.context);
      return;
    }
    if (_verificationToken == null) {
      setState(() => _error = 'Verify your email before submitting.');
      return;
    }
    AppHaptics.lightImpact();
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final other = options.reasons.any(
        (r) => r.id == _reason && r.requiresOther,
      );
      final submission = StudentSubmission(
        studentId: _studentId.text,
        name: _name.text,
        verificationToken: _verificationToken!,
        website: _website.text,
        email: _email.text,
        programId: _program ?? '',
        termId: _term ?? '',
        kind: _kind!,
        consent: _consent && _termsAccepted,
        documentTypeIds: _documents.toList(),
        purposeId: _purpose,
        purposeOtherText: _purposeOther.text.trim(),
        consentVersion: _acceptedTermsVersion,
        reasonId: _reason,
        otherReason: other ? _other.text.trim() : null,
        destinationId: _destination,
      );
      final repository = ref.read(studentRepositoryProvider);
      final reference = _resubmitting
          ? await repository.resubmit(
              widget.resubmission!.request.id,
              submission,
            )
          : await repository.submit(submission);
      if (mounted) setState(() => _reference = reference);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is AppException
              ? error.message
              : 'Submission could not be confirmed. Use Check Status before trying again, especially if your connection was interrupted.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AccountScaffold(
      title: _resubmitting ? 'Resubmit clearance' : 'Request clearance',
      showTitle: false,
      alwaysShowBack: true,
      busy: _busy,
      hasUnsavedChanges: () =>
          _reference == null &&
          ([_name, _email, _other].any((c) => c.text.isNotEmpty) ||
              (!_resubmitting &&
                  (_studentId.text.isNotEmpty ||
                      _kind != null ||
                      _program != null ||
                      _term != null)) ||
              _reason != null ||
              _destination != null ||
              _consent ||
              _termsAccepted ||
              _documents.isNotEmpty ||
              _purpose != null),
      showSignOut: false,
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: AppTheme.screenPadding,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _reference != null
                          ? _receipt()
                          : ref
                                .watch(studentOptionsProvider)
                                .when(
                                  loading: () => const LoadingSkeleton(
                                    label: 'Loading student options',
                                  ),
                                  error: (error, _) => AppCard(
                                    child: Column(
                                      children: [
                                        InlineMessage(
                                          error is AppException
                                              ? error.message
                                              : 'Could not load student options. Check your connection and try again.',
                                          isError: true,
                                        ),
                                        PrimaryButton(
                                          label: 'Try again',
                                          icon: Icons.refresh,
                                          onPressed: () => ref.invalidate(
                                            studentOptionsProvider,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  data: _requestForm,
                                ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Future<void> _showPrivacyNotice() => showAppBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => SingleChildScrollView(
      padding: AppTheme.screenPadding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(title: 'Data privacy notice'),
          const SizedBox(height: 12),
          Text(ref.read(requestChoicesProvider).asData?.value.privacy ?? ''),
          const SizedBox(height: 16),
          AppTextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    ),
  );

  Widget _receipt() => AppCard(
    title: _resubmitting ? 'Request resubmitted' : 'Request submitted',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(
          Icons.check_circle_outline,
          size: 56,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: 12),
        const Text('Your reference code'),
        const SizedBox(height: 8),
        ReferenceCodeRow(code: _reference!),
        Text(
          _resubmitting
              ? 'Your reference code is unchanged. Your request resumes at the step that rejected it. Earlier approvals are kept.'
              : 'Save this code. The Registrar will verify your request before it reaches the signatories. You can check progress anytime using this reference number.',
        ),
        const SizedBox(height: 24),
        PrimaryButton(
          label: 'Check Status',
          icon: Icons.fact_check_outlined,
          onPressed: () =>
              _resubmitting ? context.pop(true) : context.go('/student/status'),
        ),
        AppTextButton(
          onPressed: () => context.go('/'),
          child: const Text('Back to home'),
        ),
      ],
    ),
  );

  Widget _requestForm(StudentOptions options) {
    final choices = ref.watch(requestChoicesProvider);
    final kinds = StudentKind.values
        .where((k) => options.activeTypes.contains(k.type))
        .toList();
    final available =
        choices.hasValue &&
        (_resubmitting ||
            (options.programs.isNotEmpty && options.terms.isNotEmpty));
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: _resubmitting
                ? 'Correct your request'
                : 'Request student clearance',
          ),
          const SizedBox(height: 8),
          Text(
            'No account is needed. Enter your details as they appear in your school records.',
            style: AppTheme.requestProgram,
          ),
          const SizedBox(height: 24),
          if (_resubmitting) ...[
            const InlineMessage(
              'Correct and resubmit your rejected request. It resumes at the step that rejected it.',
            ),
            ReferenceCodeRow(code: widget.resubmission!.request.reference),
            Text(
              '${widget.resubmission!.request.program}\n${widget.resubmission!.request.term}\n${_kind!.label}',
            ),
            InlineMessage(
              widget.resubmission!.request.rejection ?? 'Review your details.',
              isError: true,
            ),
            const Text(
              'Re-enter your name, email, and any required survey answers. Earlier approvals are kept. Your identity, program, term, and student status stay the same; contact the Registrar if those need correction.',
            ),
          ] else
            AppSelectField<StudentKind>(
              initialValue: _kind,
              label: 'Student status',
              options: kinds
                  .map((k) => AppSelectOption(value: k, label: k.label))
                  .toList(),
              onChanged: _busy
                  ? null
                  : (kind) => setState(() {
                      _kind = kind;
                      _reason = null;
                      _destination = null;
                      _other.clear();
                      _error = null;
                    }),
              validator: (kind) =>
                  kind == null ? 'Choose your student status.' : null,
            ),
          if (_kind == StudentKind.exempt) ...[
            const InlineMessage(
              'Clearance not required. Regular non-graduating FHE-covered students do not need term clearance.',
            ),
          ] else ...[
            if (!available)
              const InlineMessage(
                'Requests are not available yet. The Registrar must configure active programs and open an academic term.',
                isError: true,
              ),
            const SizedBox(height: 12),
            if (!_resubmitting)
              AppTextField(
                controller: _studentId,
                enabled: !_busy,
                maxLength: 40,
                textCapitalization: TextCapitalization.characters,
                autocorrect: false,
                label: 'Student ID',
                textInputAction: TextInputAction.next,
                validator: validateStudentId,
              ),
            const SizedBox(height: 12),
            AppTextField(
              controller: _name,
              enabled: !_busy,
              maxLength: 150,
              textCapitalization: TextCapitalization.words,
              label: 'Full name',
              textInputAction: TextInputAction.next,
              validator: (value) => (value?.trim().isEmpty ?? true)
                  ? 'Enter your full name.'
                  : null,
            ),
            const SizedBox(height: 12),
            EmailVerification(
              emailController: _email,
              enabled: !_busy,
              website: () => _website.text,
              onVerified: (token) => setState(() => _verificationToken = token),
            ),
            // Hidden bot trap; excluded from keyboard and accessibility navigation.
            Offstage(
              child: ExcludeFocus(
                child: ExcludeSemantics(
                  child: TextField(
                    controller: _website,
                    autofillHints: const [],
                    decoration: const InputDecoration(labelText: 'Website'),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (!_resubmitting)
              StudentSelectField(
                label: 'Program',
                value: _program,
                options: options.programs,
                enabled: !_busy,
                onChanged: (value) => setState(() {
                  _program = value;
                  if (_destination == value) _destination = null;
                }),
              ),
            const SizedBox(height: 12),
            if (!_resubmitting)
              StudentSelectField(
                label: 'Academic term',
                value: _term,
                options: options.terms,
                enabled: !_busy,
                onChanged: (value) => setState(() => _term = value),
              ),
            const SizedBox(height: 12),
            choices.when(
              loading: () =>
                  const LoadingSkeleton(label: 'Loading request choices'),
              error: (_, _) => Column(
                children: [
                  const InlineMessage(
                    'Could not load documents and consent text.',
                    isError: true,
                  ),
                  AppTextButton(
                    onPressed: () => ref.invalidate(requestChoicesProvider),
                    child: const Text('Retry'),
                  ),
                ],
              ),
              data: (choices) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionHeader(
                    title: 'Documents requested',
                    compact: true,
                  ),
                  FormField<Set<String>>(
                    validator: (_) => _documents.isEmpty
                        ? 'Choose at least one document.'
                        : null,
                    builder: (field) => Column(
                      children: [
                        for (final document in choices.documents)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(document['label'] as String),
                            value: _documents.contains(document['id']),
                            onChanged: _busy
                                ? null
                                : (value) => setState(() {
                                    if (value == true) {
                                      _documents.add(document['id'] as String);
                                    } else {
                                      _documents.remove(document['id']);
                                    }
                                    field.didChange(_documents);
                                  }),
                          ),
                        if (field.hasError)
                          Text(
                            field.errorText!,
                            style: AppTheme.errorText(context),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  AppSelectField<String>(
                    label: 'Purpose',
                    initialValue: _purpose,
                    otherController: _purposeOther,
                    otherLabel: 'Other purpose',
                    options: choices.purposes
                        .map(
                          (p) => AppSelectOption(
                            value: p['id'] as String,
                            label: p['label'] as String,
                            requiresText: p['requires_other_text'] == true,
                          ),
                        )
                        .toList(),
                    validator: (value) =>
                        value == null ? 'Choose a purpose.' : null,
                    onChanged: _busy
                        ? null
                        : (value) => setState(() => _purpose = value),
                  ),
                ],
              ),
            ),
            if (_kind?.needsSurvey ?? false) ...[
              const SizedBox(height: 24),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionHeader(title: 'Exit survey (required)', compact: true),
                  const SizedBox(height: 12),
                  Column(
                    children: [
                      const Text(
                        'What is your main reason for shifting or transferring?',
                      ),
                      const SizedBox(height: 12),
                      StudentSelectField(
                        label: 'Reason',
                        value: _reason,
                        options: options.reasons,
                        otherController: _other,
                        enabled: !_busy,
                        onChanged: (value) => setState(() {
                          _reason = value;
                          _other.clear();
                        }),
                      ),
                      if (_kind == StudentKind.shiftee) ...[
                        const SizedBox(height: 12),
                        StudentSelectField(
                          label: 'Destination course',
                          value: _destination,
                          options: options.programs
                              .where((p) => p.id != _program)
                              .toList(),
                          enabled: !_busy,
                          onChanged: (value) =>
                              setState(() => _destination = value),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ],
            const SizedBox(height: 24),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionHeader(title: 'Data privacy notice', compact: true),
                const SizedBox(height: 12),
                Column(
                  children: [
                    Text(
                      'We use your details only to process this clearance. Updates go to the email you provide.',
                      style: AppTheme.requestProgram,
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: AppTextButton(
                        isLink: true,
                        onPressed: _showPrivacyNotice,
                        child: const Text('Read full notice'),
                      ),
                    ),
                    if (choices.asData?.value case final texts?)
                      TermsConsentRow(
                        accepted:
                            _termsAccepted &&
                            _acceptedTermsVersion == texts.version,
                        terms: texts.terms,
                        version: texts.version,
                        onChanged: _busy
                            ? null
                            : (value) => setState(() {
                                _termsAccepted = value;
                                _acceptedTermsVersion = value
                                    ? texts.version
                                    : null;
                              }),
                      ),
                    FormField<bool>(
                      initialValue: _consent,
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      validator: (value) => value == true
                          ? null
                          : 'Your consent is required to submit.',
                      builder: (field) => Column(
                        children: [
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            value: _consent,
                            title: const Text(
                              'I have read the notice and consent to processing my data for clearance.',
                            ),
                            onChanged: _busy
                                ? null
                                : (value) {
                                    field.didChange(value ?? false);
                                    setState(() => _consent = value ?? false);
                                  },
                          ),
                          if (field.hasError)
                            Text(
                              field.errorText!,
                              style: AppTheme.errorText(context),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (_error != null) InlineMessage(_error!, isError: true),
            const SizedBox(height: 24),
            PrimaryButton(
              label: _busy
                  ? 'Submitting...'
                  : _resubmitting
                  ? 'Resubmit request'
                  : 'Submit request',
              isLoading: _busy,
              icon: Icons.send_outlined,
              onPressed: _busy || !available || _verificationToken == null
                  ? null
                  : () => _submit(options),
            ),
          ],
          const SizedBox(height: 12),
          if (!_resubmitting)
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Already submitted?', style: AppTheme.requestProgram),
                AppTextButton(
                  isLink: true,
                  onPressed: _busy
                      ? null
                      : () => context.push('/student/status'),
                  child: const Text('Check status'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
