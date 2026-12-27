import '../core/utils/app_haptics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../auth/application/auth_controller.dart';
import '../auth/domain/staff_profile.dart';
import '../core/config/supabase_provider.dart';
import '../core/theme/app_theme.dart';
import '../core/utils/app_error.dart';
import '../core/widgets/app_confirm_dialog.dart';
import '../core/widgets/comment_row.dart';
import '../core/widgets/hold_banner.dart';
import '../core/widgets/app_select_field.dart';
import '../core/widgets/app_text_field.dart';
import '../core/widgets/design_widgets.dart';
import '../core/widgets/inline_message.dart';
import '../core/widgets/primary_button.dart';
import '../core/widgets/secondary_button.dart';
import '../student/domain/student_clearance.dart';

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
      loading: () => const Text('Loading comments and holds...'),
      error: (e, _) => Column(
        children: [
          InlineMessage(userMessage(e), isError: true),
          SecondaryButton(
            label: 'Retry comments and holds',
            onPressed: () => ref.invalidate(deficiencyProvider(requestId)),
          ),
        ],
      ),
      data: (data) {
        final types = (data['types'] as List).cast<Map<String, dynamic>>();
        final editable =
            enabled &&
            [
              'submitted',
              'in_progress',
              'awaiting_final_confirmation',
              'rejected',
            ].contains(status);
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
            Text(
              'Comments and holds',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (enabled &&
                status != 'voided' &&
                profile?.role != StaffRole.admin)
              SecondaryButton(
                label: 'Add comment',
                onPressed: () async {
                  await showAppBottomSheet<bool>(
                    context: context,
                    isScrollControlled: true,
                    isDismissible: false,
                    enableDrag: false,
                    builder: (_) => _DeficiencyForm(
                      requestId: requestId,
                      status: status,
                      types: types,
                      commentOnly: true,
                    ),
                  );
                  ref.invalidate(deficiencyProvider(requestId));
                },
              ),
            for (final comment in (data['comments'] as List? ?? []))
              if (!(data['deficiencies'] as List).any(
                (h) => h['comment_id'] == comment['id'],
              ))
                CommentRow(data: Map<String, dynamic>.from(comment as Map)),
            if (editable &&
                profile?.role != StaffRole.admin &&
                types.isNotEmpty)
              SecondaryButton(
                label: 'Add hold',
                icon: Icons.add,
                onPressed: () => open(),
              ),
            if ((data['deficiencies'] as List).isEmpty)
              const Text('No holds recorded.'),
            for (final row in data['deficiencies'] as List) ...[
              const SizedBox(height: 12),
              HoldBanner(
                data: Map<String, dynamic>.from(row as Map),
                body:
                    (data['comments'] as List? ?? [])
                            .where((c) => c['id'] == row['comment_id'])
                            .firstOrNull?['body']
                        as String?,
              ),
              if (row['resolved_at'] != null)
                Text(
                  'Resolved · ${displayDate(row['resolved_at'] as String)}',
                  style: AppTheme.requestProgram,
                )
              else if (editable &&
                  (profile?.role == StaffRole.registrar ||
                      profile?.role == StaffRole.admin ||
                      profile?.id == row['created_by']))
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

Future<bool> showAddHold(
  BuildContext context,
  WidgetRef ref,
  String id,
  String status,
) async {
  final data = await ref.read(deficiencyProvider(id).future);
  if (!context.mounted) return false;
  final saved = await showAppBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    builder: (_) => _DeficiencyForm(
      requestId: id,
      status: status,
      types: (data['types'] as List).cast<Map<String, dynamic>>(),
    ),
  );
  ref.invalidate(deficiencyProvider(id));
  return saved == true;
}

class _DeficiencyForm extends ConsumerStatefulWidget {
  const _DeficiencyForm({
    required this.requestId,
    required this.status,
    required this.types,
    this.item,
    this.commentOnly = false,
  });
  final bool commentOnly;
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
  String? _semester, _year;
  bool _proof = false;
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
          message: 'Your unsaved note will be discarded.',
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
      title: _resolving
          ? 'Mark hold resolved?'
          : widget.commentOnly
          ? 'Add comment?'
          : 'Add hold?',
      message: _resolving
          ? 'Record that this requirement has been resolved?'
          : 'The student will see these details in Check Status.',
      confirmLabel: _resolving
          ? 'Mark resolved'
          : widget.commentOnly
          ? 'Add comment'
          : 'Add hold',
    );
    if (!mounted) return;
    if (!accepted) {
      setState(() => _busy = false);
      return;
    }
    try {
      AppHaptics.lightImpact();
      final db = ref.read(supabaseClientProvider)!;
      await db.rpc(
        widget.commentOnly
            ? 'add_request_comment'
            : _resolving
            ? 'resolve_request_hold'
            : 'add_request_hold',
        params: {
          if (widget.commentOnly) ...{
            'p_request_id': widget.requestId,
            'p_body': _fields[4].text.trim(),
          } else ...{
            'p_expected_status': widget.status,
            if (_resolving) ...{
              'p_hold_id': widget.item!['id'],
              'p_resolution_note': _fields[4].text.trim(),
            } else ...{
              'p_request_id': widget.requestId,
              'p_type_id': _type,
              'p_body': _fields[4].text.trim(),
              'p_subject_code': _academic ? _fields[0].text.trim() : null,
              'p_subject_title': _academic ? _fields[1].text.trim() : null,
              'p_term_received': _academic ? '$_semester, $_year' : null,
              'p_days_to_comply': int.tryParse(_fields[3].text),
              'p_requires_proof': _proof,
            },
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
                  _resolving
                      ? 'Mark resolved'
                      : widget.commentOnly
                      ? 'Add comment'
                      : 'Add hold',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                if (!_resolving && !widget.commentOnly) ...[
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
                    AppSelectField<String>(
                      label: 'Semester',
                      options: const [
                        AppSelectOption(
                          value: '1st Semester',
                          label: '1st Semester',
                        ),
                        AppSelectOption(
                          value: '2nd Semester',
                          label: '2nd Semester',
                        ),
                        AppSelectOption(value: 'Summer', label: 'Summer'),
                      ],
                      onChanged: _busy
                          ? null
                          : (v) => setState(() {
                              _semester = v;
                              _dirty = true;
                            }),
                      validator: (v) => v == null ? 'Choose a semester.' : null,
                    ),
                    const SizedBox(height: 12),
                    AppSelectField<String>(
                      label: 'School year',
                      options: List.generate(80, (i) {
                        final year = DateTime.now().year + 1 - i;
                        return AppSelectOption(
                          value: '$year-${year + 1}',
                          label: '$year-${year + 1}',
                        );
                      }),
                      onChanged: _busy
                          ? null
                          : (v) => setState(() {
                              _year = v;
                              _dirty = true;
                            }),
                      validator: (v) =>
                          v == null ? 'Choose a school year.' : null,
                    ),
                  ],
                  const SizedBox(height: 12),
                  AppTextField(
                    label: 'Days to comply (optional)',
                    controller: _fields[3],
                    enabled: !_busy,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() => _dirty = true),
                    validator: (v) =>
                        (v ?? '').isEmpty ||
                            (int.tryParse(v!) != null &&
                                int.parse(v) >= 0 &&
                                int.parse(v) <= 3650)
                        ? null
                        : 'Enter 0 to 3650 days.',
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Require proof'),
                    value: _proof,
                    onChanged: _busy
                        ? null
                        : (v) => setState(() {
                            _proof = v ?? false;
                            _dirty = true;
                          }),
                  ),
                ],
                _field(
                  4,
                  _resolving ? 'Resolution note' : 'Details',
                  2000,
                  multiline: true,
                ),
                if (_error != null) InlineMessage(_error!, isError: true),
                PrimaryButton(
                  label: _busy
                      ? 'Saving...'
                      : _resolving
                      ? 'Mark resolved'
                      : widget.commentOnly
                      ? 'Add comment'
                      : 'Add hold',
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
