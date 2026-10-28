import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/section_card.dart';
import '../data/student_repository.dart';
import '../domain/student_clearance.dart';
import 'student_fields.dart';

class RequestClearanceScreen extends ConsumerStatefulWidget {
  const RequestClearanceScreen({super.key});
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
  DateTime? _birthdate;
  StudentKind? _kind;
  String? _program, _term, _reason, _destination;
  bool _consent = false;
  bool _busy = false;
  String? _error, _reference;

  @override
  void dispose() {
    for (final controller in [_studentId, _name, _email, _other]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _submit(StudentOptions options) async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final other = options.reasons.any(
        (r) => r.id == _reason && r.requiresOther,
      );
      final reference = await ref
          .read(studentRepositoryProvider)
          .submit(
            StudentSubmission(
              studentId: _studentId.text,
              name: _name.text,
              birthdate: _birthdate!,
              email: _email.text,
              programId: _program!,
              termId: _term!,
              kind: _kind!,
              consent: _consent,
              reasonId: _reason,
              otherReason: other ? _other.text.trim() : null,
              destinationId: _destination,
            ),
          );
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
      title: 'Request clearance',
      showSignOut: false,
      actions: [
        TextButton(
          onPressed: _busy ? null : () => context.push('/student/status'),
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
          ),
          child: const Text('Check Status'),
        ),
      ],
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: _reference != null
                ? _receipt()
                : ref
                      .watch(studentOptionsProvider)
                      .when(
                        loading: () =>
                            const Center(child: CircularProgressIndicator()),
                        error: (error, _) => SectionCard(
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
                                onPressed: () =>
                                    ref.invalidate(studentOptionsProvider),
                              ),
                            ],
                          ),
                        ),
                        data: _requestForm,
                      ),
          ),
        ),
      ),
    ),
  );

  Widget _receipt() => SectionCard(
    title: 'Request submitted',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(
          Icons.check_circle_outline,
          size: 56,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: 16),
        const Text('Your reference code'),
        const SizedBox(height: 8),
        SelectableText(
          _reference!,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        TextButton.icon(
          icon: const Icon(Icons.copy),
          label: const Text('Copy reference code'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: _reference!));
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Reference code copied.')),
              );
            }
          },
        ),
        const Text(
          'Save this code. The Registrar will verify your request before it reaches the signatories. You can check progress anytime using your Student ID and birthdate.',
        ),
        const SizedBox(height: 24),
        PrimaryButton(
          label: 'Check Status',
          icon: Icons.fact_check_outlined,
          onPressed: () => context.go('/student/status'),
        ),
        TextButton(
          onPressed: () => context.go('/'),
          child: const Text('Back to home'),
        ),
      ],
    ),
  );

  Widget _requestForm(StudentOptions options) {
    final kinds = StudentKind.values
        .where((k) => options.activeTypes.contains(k.type))
        .toList();
    final otherRequired = options.reasons.any(
      (r) => r.id == _reason && r.requiresOther,
    );
    final available = options.programs.isNotEmpty && options.terms.isNotEmpty;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Request student clearance',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          const Text(
            'No account is needed. Enter your details as they appear in your school records.',
          ),
          const SizedBox(height: 24),
          DropdownButtonFormField<StudentKind>(
            initialValue: _kind,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Student status'),
            items: kinds
                .map(
                  (k) => DropdownMenuItem(
                    value: k,
                    child: Text(k.label, maxLines: 2),
                  ),
                )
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
            const SizedBox(height: 16),
            TextFormField(
              controller: _studentId,
              enabled: !_busy,
              maxLength: 40,
              textCapitalization: TextCapitalization.characters,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Student ID'),
              validator: validateStudentId,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              enabled: !_busy,
              maxLength: 150,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Full name'),
              validator: (value) => (value?.trim().isEmpty ?? true)
                  ? 'Enter your full name.'
                  : null,
            ),
            const SizedBox(height: 16),
            BirthdateField(
              value: _birthdate,
              enabled: !_busy,
              onChanged: (date) => setState(() => _birthdate = date),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _email,
              enabled: !_busy,
              maxLength: 254,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Email'),
              validator: (value) =>
                  RegExp(
                    r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                  ).hasMatch(value?.trim() ?? '')
                  ? null
                  : 'Enter a valid email address.',
            ),
            const SizedBox(height: 16),
            StudentDropdown(
              label: 'Program',
              value: _program,
              options: options.programs,
              enabled: !_busy,
              onChanged: (value) => setState(() {
                _program = value;
                if (_destination == value) _destination = null;
              }),
            ),
            const SizedBox(height: 16),
            StudentDropdown(
              label: 'Academic term',
              value: _term,
              options: options.terms,
              enabled: !_busy,
              onChanged: (value) => setState(() => _term = value),
            ),
            if (_kind?.needsSurvey ?? false) ...[
              const SizedBox(height: 24),
              SectionCard(
                title: 'Exit survey (required)',
                child: Column(
                  children: [
                    const Text(
                      'What is your main reason for shifting or transferring?',
                    ),
                    const SizedBox(height: 16),
                    StudentDropdown(
                      label: 'Reason',
                      value: _reason,
                      options: options.reasons,
                      enabled: !_busy,
                      onChanged: (value) => setState(() {
                        _reason = value;
                        _other.clear();
                      }),
                    ),
                    if (otherRequired) ...[
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _other,
                        enabled: !_busy,
                        maxLength: 2000,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Other reason',
                        ),
                        validator: (value) => (value?.trim().isEmpty ?? true)
                            ? 'Please explain your reason.'
                            : null,
                      ),
                    ],
                    if (_kind == StudentKind.shiftee) ...[
                      const SizedBox(height: 16),
                      StudentDropdown(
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
              ),
            ],
            const SizedBox(height: 24),
            SectionCard(
              title: 'Data privacy notice',
              child: Column(
                children: [
                  const Text(
                    'EVSU Ormoc will use your identity, birthdate, email, program, and clearance details to verify and process this request. Authorized offices will review the details needed for their step. Survey responses support school reporting. Contact the Registrar about corrections or privacy concerns.',
                  ),
                  FormField<bool>(
                    initialValue: _consent,
                    validator: (_) =>
                        _consent ? null : 'Your consent is required to submit.',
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
                                  field.didChange(value);
                                  setState(() => _consent = value ?? false);
                                },
                        ),
                        if (field.hasError)
                          Text(
                            field.errorText!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_error != null) InlineMessage(_error!, isError: true),
            const SizedBox(height: 24),
            PrimaryButton(
              label: _busy ? 'Submitting...' : 'Submit request',
              icon: Icons.send_outlined,
              onPressed: _busy || !available ? null : () => _submit(options),
            ),
          ],
          const SizedBox(height: 16),
          TextButton(
            onPressed: _busy ? null : () => context.push('/student/status'),
            child: const Text('Already submitted? Check Status'),
          ),
        ],
      ),
    );
  }
}
