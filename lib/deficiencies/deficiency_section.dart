import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../auth/application/auth_controller.dart';
import '../auth/domain/staff_profile.dart';
import '../core/config/supabase_provider.dart';
import '../core/theme/app_theme.dart';
import '../core/utils/app_error.dart';
import '../core/widgets/app_confirm_dialog.dart';
import '../core/widgets/app_date_picker_field.dart';
import '../core/widgets/app_select_field.dart';
import '../core/widgets/app_text_field.dart';
import '../core/widgets/design_widgets.dart';
import '../core/widgets/inline_message.dart';
import '../core/widgets/primary_button.dart';
import '../core/widgets/secondary_button.dart';
import '../student/domain/student_clearance.dart';
import 'deficiency_details.dart';
import 'deficiency_provider.dart';

class DeficiencySection extends ConsumerWidget {
  const DeficiencySection({
    super.key,
    required this.requestId,
    required this.status,
    this.enabled = true,
  });
  final String requestId, status;
  final bool enabled;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(deficiencyProvider(requestId));
    final profile = ref.watch(authControllerProvider).profile;
    return state.when(
      loading: () => const Text('Loading deficiencies...'),
      error: (e, _) => Column(
        children: [
          InlineMessage(userMessage(e), isError: true),
          SecondaryButton(
            label: 'Retry deficiencies',
            onPressed: () => ref.invalidate(deficiencyProvider(requestId)),
          ),
        ],
      ),
      data: (data) {
        final types = (data['types'] as List).cast<Map<String, dynamic>>();
        final editable =
            enabled &&
            status != 'completed' &&
            profile?.role != StaffRole.admin;
        Future<void> open([Map<String, dynamic>? item]) async {
          await showAppBottomSheet<bool>(
            context: context,
            isScrollControlled: true,
            isDismissible: false,
            enableDrag: false,
            builder: (_) => _DeficiencyForm(
              requestId: requestId,
              status: status,
              types: types,
              item: item,
            ),
          );
          ref.invalidate(deficiencyProvider(requestId));
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Deficiencies', style: Theme.of(context).textTheme.titleLarge),
            if (editable && types.isNotEmpty)
              SecondaryButton(
                label: 'Add deficiency',
                icon: Icons.add,
                onPressed: () => open(),
              ),
            if ((data['deficiencies'] as List).isEmpty)
              const Text('No deficiencies recorded.'),
            for (final row in data['deficiencies'] as List) ...[
              const SizedBox(height: 12),
              DeficiencyDetails(data: Map<String, dynamic>.from(row as Map)),
              if (row['resolved_at'] != null)
                Text(
                  'Resolved · ${displayDate(row['resolved_at'] as String)}',
                  style: AppTheme.requestProgram,
                )
              else if (editable &&
                  (profile?.role == StaffRole.registrar ||
                      (data['allowed'] as List).contains(row['type'])))
                SecondaryButton(
                  label: 'Mark resolved',
                  onPressed: () => open(Map<String, dynamic>.from(row)),
                ),
              AppTheme.historyDivider,
            ],
          ],
        );
      },
    );
  }
}

class _DeficiencyForm extends ConsumerStatefulWidget {
  const _DeficiencyForm({
    required this.requestId,
    required this.status,
    required this.types,
    this.item,
  });
  final String requestId, status;
  final List<Map<String, dynamic>> types;
  final Map<String, dynamic>? item;
  @override
  ConsumerState<_DeficiencyForm> createState() => _DeficiencyFormState();
}

class _DeficiencyFormState extends ConsumerState<_DeficiencyForm> {
  final _form = GlobalKey<FormState>();
  final _fields = List.generate(5, (_) => TextEditingController());
  final _keys = List.generate(5, (_) => GlobalKey());
  String? _type, _error;
  DateTime? _deadline;
  bool _busy = false, _dirty = false, _saved = false;
  bool get _resolving => widget.item != null;
  bool get _academic => widget.types.any(
    (t) => t['code'] == _type && t['requires_academic_details'] == true,
  );
  @override
  void dispose() {
    for (final c in _fields) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _cancel() async {
    if (_busy) return;
    if (!_dirty ||
        await showAppConfirmDialog(
          context,
          title: 'Discard changes?',
          message: 'Your unsaved deficiency details will be discarded.',
          confirmLabel: 'Discard',
        )) {
      if (mounted) {
        setState(() => _saved = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.pop(context);
        });
      }
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    if (!_form.currentState!.validate()) {
      for (final key in _keys) {
        final field = key.currentContext
            ?.findAncestorStateOfType<FormFieldState<String>>();
        if (field?.hasError ?? false) {
          await Scrollable.ensureVisible(key.currentContext!);
          break;
        }
      }
      return;
    }
    setState(() => _busy = true);
    final accepted = await showAppConfirmDialog(
      context,
      title: _resolving ? 'Mark deficiency resolved?' : 'Add deficiency?',
      message: _resolving
          ? 'Record that this requirement has been resolved?'
          : 'The student will see these details in Check Status.',
      confirmLabel: _resolving ? 'Mark resolved' : 'Add deficiency',
    );
    if (!mounted) return;
    if (!accepted) {
      setState(() => _busy = false);
      return;
    }
    try {
      HapticFeedback.lightImpact();
      final db = ref.read(supabaseClientProvider)!;
      await db.rpc(
        _resolving ? 'resolve_request_deficiency' : 'add_request_deficiency',
        params: {
          'p_expected_status': widget.status,
          'p_remarks': _fields[4].text.trim(),
          if (_resolving)
            'p_deficiency_id': widget.item!['id']
          else ...{
            'p_request_id': widget.requestId,
            'p_type': _type,
            'p_subject_code': _academic ? _fields[0].text.trim() : null,
            'p_subject_title': _academic ? _fields[1].text.trim() : null,
            'p_term_received': _academic ? _fields[2].text.trim() : null,
            'p_description': _academic ? null : _fields[3].text.trim(),
            'p_deadline': _academic && _deadline != null
                ? dateOnly(_deadline!)
                : null,
          },
        },
      );
      if (mounted) {
        setState(() {
          _saved = true;
          _busy = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.pop(context, true);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = userMessage(e);
          _busy = false;
        });
      }
    }
  }

  Widget _field(int i, String label, int limit, {bool multiline = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AppTextField(
          label: label,
          controller: _fields[i],
          enabled: !_busy,
          maxLength: limit,
          maxLines: multiline ? 3 : 1,
          keyboardType: multiline
              ? TextInputType.multiline
              : TextInputType.text,
          textInputAction: i == 4 ? TextInputAction.done : TextInputAction.next,
          onChanged: (_) => setState(() => _dirty = true),
          validator: (v) => (v ?? '').trim().isEmpty
              ? 'Enter ${label.toLowerCase()}.'
              : v!.length > limit
              ? 'Use up to $limit characters.'
              : null,
          suffixIcon: SizedBox(key: _keys[i], width: 0, height: 0),
        ),
      );
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _saved || (!_busy && !_dirty),
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _cancel();
    },
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Padding(
          padding: AppTheme.screenPadding,
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _resolving ? 'Mark resolved' : 'Add deficiency',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                if (!_resolving) ...[
                  AppSelectField<String>(
                    label: 'Type',
                    options: widget.types
                        .map(
                          (t) => AppSelectOption(
                            value: t['code'] as String,
                            label: t['name'] as String,
                          ),
                        )
                        .toList(),
                    onChanged: _busy
                        ? null
                        : (v) => setState(() {
                            _type = v;
                            _dirty = true;
                          }),
                    validator: (v) => v == null ? 'Choose a type.' : null,
                  ),
                  const SizedBox(height: 12),
                  if (_academic) ...[
                    _field(0, 'Subject code', 100),
                    _field(1, 'Subject title', 300),
                    _field(2, 'Term received', 200),
                    AppDatePickerField(
                      label: 'Deadline (optional)',
                      required: false,
                      value: _deadline,
                      enabled: !_busy,
                      lastDate: DateTime(2200),
                      onChanged: (v) => setState(() {
                        _deadline = v;
                        _dirty = true;
                      }),
                    ),
                    if (_deadline != null)
                      SecondaryButton(
                        label: 'Clear deadline',
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                _deadline = null;
                                _dirty = true;
                              }),
                      ),
                    const SizedBox(height: 12),
                  ] else if (_type != null)
                    _field(3, 'Description', 2000, multiline: true),
                ],
                _field(
                  4,
                  _resolving ? 'Resolution remarks' : 'Remarks',
                  2000,
                  multiline: true,
                ),
                if (_error != null) InlineMessage(_error!, isError: true),
                PrimaryButton(
                  label: _busy
                      ? 'Saving...'
                      : _resolving
                      ? 'Mark resolved'
                      : 'Add deficiency',
                  isLoading: _busy,
                  onPressed: _busy ? null : _save,
                ),
                SecondaryButton(
                  label: 'Cancel',
                  onPressed: _busy ? null : _cancel,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
