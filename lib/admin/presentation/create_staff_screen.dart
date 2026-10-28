import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../auth/domain/staff_profile.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/section_card.dart';
import '../data/admin_repository.dart';

class CreateStaffScreen extends ConsumerStatefulWidget {
  const CreateStaffScreen({super.key});
  @override
  ConsumerState<CreateStaffScreen> createState() => _CreateStaffScreenState();
}

class _CreateStaffScreenState extends ConsumerState<CreateStaffScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  StaffRole _role = StaffRole.staff;
  String? _positionId;
  String? _departmentId;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final account = await ref
          .read(adminRepositoryProvider)
          .createStaff(
            name: _name.text,
            email: _email.text,
            role: _role,
            positionId: _role == StaffRole.staff ? _positionId : null,
            departmentId: _departmentId,
          );
      if (!mounted) return;
      ref.invalidate(staffPageProvider);
      // Password stays only in this dialog's memory; never persist or log it.
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => _CreatedAccountDialog(account: account),
      );
      if (mounted) context.go('/admin');
    } catch (error) {
      if (mounted) setState(() => _error = userMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = ref.watch(accountOptionsProvider);
    return PopScope(
      canPop: !_busy,
      child: AccountScaffold(
        title: 'Create staff account',
        showSignOut: !_busy,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: options.when(
                loading: () => const CircularProgressIndicator(
                  semanticsLabel: 'Loading positions and departments',
                ),
                error: (error, _) => Column(
                  children: [
                    InlineMessage(userMessage(error), isError: true),
                    PrimaryButton(
                      label: 'Try again',
                      onPressed: () => ref.invalidate(accountOptionsProvider),
                    ),
                  ],
                ),
                data: (data) => SectionCard(
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'A temporary password will be shown once after creation. Share it privately with the staff member.',
                        ),
                        const SizedBox(height: 24),
                        TextFormField(
                          controller: _name,
                          enabled: !_busy,
                          maxLength: 150,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'Full name',
                          ),
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                              ? 'Enter the staff member’s name.'
                              : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _email,
                          enabled: !_busy,
                          keyboardType: TextInputType.emailAddress,
                          autocorrect: false,
                          maxLength: 254,
                          decoration: const InputDecoration(labelText: 'Email'),
                          validator: (value) =>
                              RegExp(
                                r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                              ).hasMatch(value?.trim() ?? '')
                              ? null
                              : 'Enter a valid email address.',
                        ),
                        const SizedBox(height: 16),
                        DropdownButtonFormField<StaffRole>(
                          initialValue: _role,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Account role',
                          ),
                          items: [
                            for (final role in [
                              StaffRole.staff,
                              StaffRole.registrar,
                            ])
                              DropdownMenuItem(
                                value: role,
                                child: Text(role.label),
                              ),
                          ],
                          onChanged: _busy
                              ? null
                              : (value) => setState(() {
                                  _role = value!;
                                  _positionId = null;
                                }),
                        ),
                        if (_role == StaffRole.staff) ...[
                          const SizedBox(height: 16),
                          DropdownButtonFormField<String>(
                            key: ValueKey('position-$_role'),
                            initialValue: _positionId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Position',
                            ),
                            items: [
                              for (final option in data.positions)
                                DropdownMenuItem(
                                  value: option.id,
                                  child: Text(
                                    option.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: _busy
                                ? null
                                : (value) =>
                                      setState(() => _positionId = value),
                            validator: (value) =>
                                value == null ? 'Choose a position.' : null,
                          ),
                          if (data.positions.isEmpty)
                            const InlineMessage(
                              'No active positions are available. Contact the project administrator.',
                            ),
                        ],
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String>(
                          initialValue: _departmentId ?? '',
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Department',
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: '',
                              child: Text('No department / campus-wide'),
                            ),
                            for (final option in data.departments)
                              DropdownMenuItem(
                                value: option.id,
                                child: Text(
                                  option.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: _busy
                              ? null
                              : (value) => setState(
                                  () => _departmentId = value == ''
                                      ? null
                                      : value,
                                ),
                          validator: (value) {
                            final needsDepartment =
                                _role == StaffRole.staff &&
                                data.positions.any(
                                  (p) =>
                                      p.id == _positionId && p.departmentScoped,
                                );
                            return needsDepartment &&
                                    (value == null || value.isEmpty)
                                ? 'This position requires a department.'
                                : null;
                          },
                        ),
                        if (data.departments.isEmpty)
                          const InlineMessage(
                            'No departments are available yet. A Department Head needs an assigned department.',
                          ),
                        if (_error != null)
                          InlineMessage(_error!, isError: true),
                        const SizedBox(height: 24),
                        PrimaryButton(
                          label: _busy ? 'Creating account…' : 'Create account',
                          icon: Icons.person_add_alt_1,
                          onPressed: _busy ? null : _submit,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CreatedAccountDialog extends StatefulWidget {
  const _CreatedAccountDialog({required this.account});
  final CreatedAccount account;
  @override
  State<_CreatedAccountDialog> createState() => _CreatedAccountDialogState();
}

class _CreatedAccountDialogState extends State<_CreatedAccountDialog> {
  bool _show = false;
  bool _copied = false;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: AlertDialog(
      title: const Text('Account created'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SelectableText(widget.account.email),
            const SizedBox(height: 16),
            const Text('Temporary password'),
            const SizedBox(height: 8),
            SelectableText(
              _show ? widget.account.temporaryPassword : '••••••••••••',
            ),
            TextButton.icon(
              onPressed: () => setState(() => _show = !_show),
              icon: Icon(
                _show
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
              label: Text(_show ? 'Hide password' : 'Show password'),
            ),
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(text: widget.account.temporaryPassword),
                );
                if (mounted) setState(() => _copied = true);
              },
              icon: const Icon(Icons.copy),
              label: Text(_copied ? 'Copied' : 'Copy password'),
            ),
            const SizedBox(height: 12),
            const Text(
              'Save and share this password privately before closing. It will not be shown again. The staff member must replace it at first login.',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}
