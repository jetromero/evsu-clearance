import 'setup_form_layout.dart';
import '../../core/widgets/responsive_layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/config/supabase_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/app_confirm_dialog.dart';
import '../../core/widgets/app_select_field.dart';
import '../../core/widgets/app_date_picker_field.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/design_widgets.dart';

class SetupManagementScreen extends ConsumerStatefulWidget {
  const SetupManagementScreen({super.key, required this.section});
  final String section;
  @override
  ConsumerState<SetupManagementScreen> createState() => _SetupState();
}

class _SetupState extends ConsumerState<SetupManagementScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(), _code = TextEditingController();
  final Map<String, TextEditingController> _numbers = {};
  final Map<String, dynamic> _settings = {};
  List<Map<String, dynamic>> _rows = [], _staff = [];
  bool _loading = true,
      _busy = false,
      _dirty = false,
      _active = true,
      _academic = false;
  String? _error, _owner, _delegate, _editing;
  DateTime? _start, _end;
  static const labels = {
    'approval_pin_required': 'Require approval PIN',
    'approval_pin_grace_minutes': 'PIN grace minutes',
    'web_inactivity_minutes': 'Inactivity timeout (minutes)',
    'show_approver_names_to_students': 'Show approver names to students',
    'allow_self_delegation': 'Allow self-delegation',
  };
  String get title => switch (widget.section) {
    'delegations' => 'Delegations',
    'domains' => 'Allowed email domains',
    'hold_types' => 'Hold types',
    _ => 'Settings',
  };
  dynamic get db => ref.read(supabaseClientProvider)!;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    for (final c in _numbers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      if (widget.section == 'delegations') {
        _staff = List<Map<String, dynamic>>.from(
          await db
              .from('profiles')
              .select(
                'id,full_name,role,position_id,is_active,must_change_password',
              )
              .inFilter('role', ['staff', 'registrar'])
              .order('full_name'),
        );
        _rows = List<Map<String, dynamic>>.from(
          await db
              .from('delegations')
              .select()
              .order('starts_at', ascending: false),
        );
      } else if (widget.section == 'hold_types') {
        _rows = List<Map<String, dynamic>>.from(
          await db.from('hold_types').select().order('name'),
        );
      } else {
        final keys = widget.section == 'domains'
            ? [
                'allowed_student_email_domains',
                'allowed_staff_email_domains',
                'student_email_policy',
              ]
            : labels.keys.toList();
        final rows = await db
            .from('app_settings')
            .select()
            .inFilter('key', keys);
        for (final row in rows) {
          _settings[row['key'] as String] = row['value'];
        }
        for (final key in keys) {
          if (_settings[key] is! bool) {
            _numbers
                .putIfAbsent(key, () => TextEditingController())
                .text = _settings[key] is List
                ? (_settings[key] as List).join(', ')
                : '${_settings[key] ?? ''}';
          }
        }
      }
      if (mounted) {
        setState(() {
          _loading = false;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error =
              'Could not load Setup. Check your connection and migration 028.';
        });
      }
    }
  }

  Future<void> _change(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!await showAppConfirmDialog(
        context,
        title: 'Confirm change?',
        message:
            'Save this Setup change? It will be recorded in the audit log.',
        confirmLabel: 'Save',
      )) {
        return;
      }
      await work();
      _dirty = false;
      await _load();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not save. Check values, permissions and refresh before retrying.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  String person(dynamic id) =>
      _staff.where((p) => p['id'] == id).firstOrNull?['full_name'] as String? ??
      'Unknown staff';
  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    await _change(() async {
      if (widget.section == 'delegations') {
        final owner = _staff.firstWhere((p) => p['id'] == _owner);
        await db.rpc(
          'create_delegation',
          params: {
            'p_position_id': owner['role'] == 'registrar'
                ? null
                : owner['position_id'],
            'p_delegator_profile_id': _owner,
            'p_delegate_profile_id': _delegate,
            'p_starts_at': _start!.toUtc().toIso8601String(),
            'p_ends_at': _end!.toUtc().toIso8601String(),
          },
        );
      } else if (widget.section == 'hold_types') {
        final values = {
          'name': _name.text.trim(),
          'is_active': _active,
          'requires_academic_details': _academic,
        };
        if (_editing == null) {
          await db.from('hold_types').insert({
            'code': _code.text.trim(),
            ...values,
          });
        } else {
          await db.from('hold_types').update(values).eq('code', _editing!);
        }
        _editing = null;
        _name.clear();
        _code.clear();
      } else {
        final values = <String, dynamic>{..._settings};
        for (final e in _numbers.entries) {
          values[e.key] = e.key.contains('domains')
              ? e.value.text
                    .toLowerCase()
                    .split(',')
                    .map((s) => s.trim())
                    .where((s) => s.isNotEmpty)
                    .toSet()
                    .toList()
              : e.key == 'student_email_policy'
              ? e.value.text
              : int.parse(e.value.text);
        }
        await db.rpc('save_setup_settings', params: {'p_values': values});
      }
    });
  }

  List<Widget> _layoutFields(BuildContext context, List<Widget> children) =>
      widget.section == 'domains'
      ? children
      : setupFormFields(context, children);

  List<Widget> _desktopDomains() => [
    for (final key in [
      'allowed_student_email_domains',
      'allowed_staff_email_domains',
    ])
      if (_numbers[key] != null) ...[
        AppTextField(
          label: key == 'allowed_student_email_domains'
              ? 'Allowed student email domains'
              : 'Allowed staff email domains',
          controller: _numbers[key]!,
          enabled: !_busy,
          onChanged: (_) => _dirty = true,
          validator: (v) => (v ?? '').trim().isEmpty ? 'Enter domains.' : null,
        ),
        const SizedBox(height: 6),
        Text(
          key == 'allowed_student_email_domains'
              ? 'Comma-separated domains used when the student policy is restricted to school email.'
              : 'Comma-separated domains permitted for new staff accounts.',
          style: AppTheme.requestMetadata,
        ),
        const SizedBox(height: 16),
      ],
    if (_numbers['student_email_policy'] != null) ...[
      AppSelectField<String>(
        label: 'Student email policy',
        initialValue: _numbers['student_email_policy']!.text,
        options: const [
          AppSelectOption(value: 'any_verified', label: 'Any verified email'),
          AppSelectOption(
            value: 'evsu_only',
            label: 'Allowed school domains only',
          ),
        ],
        onChanged: _busy
            ? null
            : (v) {
                _numbers['student_email_policy']!.text = v!;
                _dirty = true;
              },
      ),
      const SizedBox(height: 6),
      Text(
        'Students must verify their email with a code under either policy.',
        style: AppTheme.requestMetadata,
      ),
    ],
  ];

  @override
  Widget build(BuildContext context) => AccountScaffold(
    title: title,
    backFallback: '/admin/setup',
    alwaysShowBack: true,
    busy: _busy,
    hasUnsavedChanges: () => _dirty,
    child: RefreshIndicator(
      onRefresh: () async {
        if (_busy) return;
        if (_dirty &&
            !await showAppConfirmDialog(
              context,
              title: 'Discard changes?',
              message: 'Reload saved values?',
              confirmLabel: 'Discard',
            )) {
          return;
        }
        _dirty = false;
        await _load();
      },
      child: ListView(
        padding: AppTheme.screenPadding,
        children: [
          Align(
            alignment: sizeClass(context) == AppSizeClass.expanded
                ? Alignment.topLeft
                : Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: sizeClass(context) == AppSizeClass.expanded
                    ? 640
                    : AppTheme.studentContentMaxWidth,
              ),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _layoutFields(context, [
                    if (_loading) const LinearProgressIndicator(),
                    if (_error != null) ...[
                      InlineMessage(_error!, isError: true),
                      TextButton(
                        onPressed: _busy ? null : _load,
                        child: const Text('Retry'),
                      ),
                    ],
                    if (widget.section == 'delegations') ...[
                      const Text(
                        'Delegating a Registrar allows QR verification and Release only, during the selected dates.',
                      ),
                      for (final r in _rows)
                        ListTile(
                          title: Text(person(r['delegate_profile_id'])),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              BadgePill(
                                label:
                                    'Acting for ${person(r['delegator_profile_id'])}',
                              ),
                              Text('${r['starts_at']} — ${r['ends_at']}'),
                              Text(
                                r['revoked_at'] != null
                                    ? 'Revoked'
                                    : DateTime.parse(
                                        r['ends_at'] as String,
                                      ).isBefore(DateTime.now())
                                    ? 'Expired'
                                    : DateTime.parse(
                                        r['starts_at'] as String,
                                      ).isAfter(DateTime.now())
                                    ? 'Scheduled'
                                    : 'Active',
                              ),
                            ],
                          ),
                          trailing: r['revoked_at'] == null
                              ? TextButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _change(() async {
                                          await db.rpc(
                                            'revoke_delegation',
                                            params: {
                                              'p_delegation_id': r['id'],
                                            },
                                          );
                                        }),
                                  child: const Text('Revoke'),
                                )
                              : null,
                        ),
                      for (final owner in [true, false])
                        AppSelectField<String>(
                          label: owner
                              ? 'Position owner or Registrar'
                              : 'Delegate',
                          initialValue: owner ? _owner : _delegate,
                          options: [
                            for (final p in _staff.where(
                              (p) =>
                                  p['is_active'] == true &&
                                  p['must_change_password'] == false &&
                                  ((owner && p['role'] == 'registrar') ||
                                      (p['role'] == 'staff' &&
                                          p['position_id'] != null)),
                            ))
                              AppSelectOption(
                                value: p['id'] as String,
                                label: p['role'] == 'registrar'
                                    ? '${p['full_name']} (Registrar)'
                                    : p['full_name'] as String,
                              ),
                          ],
                          onChanged: _busy
                              ? null
                              : (v) => setState(() {
                                  if (owner) {
                                    _owner = v;
                                  } else {
                                    _delegate = v;
                                  }
                                  _dirty = true;
                                }),
                          validator: (v) => v == null ? 'Choose staff.' : null,
                        ),
                      AppDatePickerField(
                        label: 'Start date (local midnight)',
                        value: _start,
                        lastDate: DateTime(2100),
                        enabled: !_busy,
                        onChanged: (v) => setState(() {
                          _start = v;
                          _dirty = true;
                        }),
                      ),
                      AppDatePickerField(
                        label: 'End date (exclusive, local midnight)',
                        value: _end,
                        lastDate: DateTime(2100),
                        enabled: !_busy,
                        onChanged: (v) => setState(() {
                          _end = v;
                          _dirty = true;
                        }),
                      ),
                    ] else if (widget.section == 'hold_types') ...[
                      for (final r in _rows)
                        ListTile(
                          title: Text(r['name'] as String),
                          subtitle: Text(
                            r['is_active'] == true ? 'Active' : 'Inactive',
                          ),
                          onTap: _busy
                              ? null
                              : () async {
                                  if (_dirty &&
                                      !await showAppConfirmDialog(
                                        context,
                                        title: 'Discard changes?',
                                        message: 'Open another hold type?',
                                        confirmLabel: 'Discard',
                                      )) {
                                    return;
                                  }
                                  if (mounted) {
                                    setState(() {
                                      _editing = r['code'] as String;
                                      _code.text = _editing!;
                                      _name.text = r['name'] as String;
                                      _active = r['is_active'] == true;
                                      _academic =
                                          r['requires_academic_details'] ==
                                          true;
                                      _dirty = false;
                                    });
                                  }
                                },
                        ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () async {
                                if (_dirty &&
                                    !await showAppConfirmDialog(
                                      context,
                                      title: 'Discard changes?',
                                      message: 'Discard this hold type edit?',
                                      confirmLabel: 'Discard',
                                    )) {
                                  return;
                                }
                                if (!mounted) {
                                  return;
                                }

                                setState(() {
                                  _editing = null;
                                  _code.clear();
                                  _name.clear();
                                  _dirty = false;
                                });
                              },
                        child: const Text('Add new hold type'),
                      ),
                      AppTextField(
                        label: 'Stable code',
                        controller: _code,
                        enabled: !_busy && _editing == null,
                        onChanged: (_) => _dirty = true,
                        validator: (v) =>
                            RegExp(r'^[a-z][a-z0-9_]{0,49}$').hasMatch(v ?? '')
                            ? null
                            : 'Use lowercase letters and underscores.',
                      ),
                      AppTextField(
                        label: 'Name',
                        controller: _name,
                        enabled: !_busy,
                        onChanged: (_) => _dirty = true,
                        validator: (v) =>
                            (v ?? '').trim().isEmpty ? 'Enter a name.' : null,
                      ),
                      SwitchListTile(
                        title: const Text('Active'),
                        value: _active,
                        onChanged: _busy
                            ? null
                            : (v) => setState(() {
                                _active = v;
                                _dirty = true;
                              }),
                      ),
                      SwitchListTile(
                        title: const Text('Requires academic details (INC)'),
                        value: _academic,
                        onChanged: _busy
                            ? null
                            : (v) => setState(() {
                                _academic = v;
                                _dirty = true;
                              }),
                      ),
                    ] else if (widget.section == 'domains' &&
                        sizeClass(context) == AppSizeClass.expanded)
                      ..._desktopDomains()
                    else ...[
                      for (final e in _settings.entries)
                        if (e.value is bool)
                          SwitchListTile(
                            title: Text(labels[e.key] ?? e.key),
                            value: e.value as bool,
                            onChanged: _busy
                                ? null
                                : (v) => setState(() {
                                    _settings[e.key] = v;
                                    _dirty = true;
                                  }),
                          ),
                      for (final e in _numbers.entries)
                        if (e.key == 'student_email_policy')
                          AppSelectField<String>(
                            label: 'Student email policy',
                            initialValue: e.value.text,
                            options: const [
                              AppSelectOption(
                                value: 'any_verified',
                                label: 'Any verified email',
                              ),
                              AppSelectOption(
                                value: 'evsu_only',
                                label: 'Allowed school domains only',
                              ),
                            ],
                            onChanged: _busy
                                ? null
                                : (v) {
                                    e.value.text = v!;
                                    _dirty = true;
                                  },
                          )
                        else
                          AppTextField(
                            label:
                                labels[e.key] ??
                                '${e.key.replaceAll('_', ' ')} (comma separated)',
                            controller: e.value,
                            enabled: !_busy,
                            keyboardType: e.key.contains('domains')
                                ? TextInputType.text
                                : TextInputType.number,
                            onChanged: (_) => _dirty = true,
                            validator: (v) => e.key.contains('domains')
                                ? ((v ?? '').trim().isEmpty
                                      ? 'Enter domains.'
                                      : null)
                                : (int.tryParse(v ?? '') == null
                                      ? 'Enter whole minutes.'
                                      : null),
                          ),
                    ],
                    const SizedBox(height: 24),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: PrimaryButton(
                        fullWidth: sizeClass(context) != AppSizeClass.expanded,
                        label: 'Save',
                        isLoading: _busy,
                        onPressed: _busy || _loading ? null : _save,
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
