import 'setup_form_layout.dart';
import '../../core/widgets/responsive_layout.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/config/supabase_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/app_confirm_dialog.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/design_widgets.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/section_header.dart';
import '../../student/data/request_choices.dart';

/// Database RLS restricts writes to active Admin accounts.
class RequestSetupScreen extends ConsumerWidget {
  const RequestSetupScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => AccountScaffold(
    title: 'Setup',
    isRoleTab: true,
    child: ListView(
      key: const PageStorageKey('setup-landing'),
      padding: AppTheme.screenPadding,
      children: [
        if (sizeClass(context) == AppSizeClass.expanded)
          const _DesktopSetupGroups()
        else
          ResponsiveGrid(
            children: [
              for (final entry in {
                'Positions and step order': 'positions',
                'Delegations': 'delegations',
                'Hold types': 'hold_types',
                'Allowed email domains': 'domains',
                'Settings': 'settings',
                'Document types': 'document_types',
                'Purposes': 'clearance_purposes',
                'Terms and privacy text': 'consent',
              }.entries)
                ListTile(
                  title: Text(entry.key),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/admin/setup/${entry.value}'),
                ),
            ],
          ),
      ],
    ),
  );
}

class _DesktopSetupGroups extends StatelessWidget {
  const _DesktopSetupGroups();
  @override
  Widget build(BuildContext context) {
    const groups = {
      'People and flow': [
        (
          'Positions and step order',
          'positions',
          Icons.account_tree_outlined,
          'View the clearance flow and reassign office holders.',
        ),
        (
          'Delegations',
          'delegations',
          Icons.swap_horiz,
          'Assign temporary signatories and review delegation dates.',
        ),
      ],
      'Request form': [
        (
          'Document types',
          'document_types',
          Icons.description_outlined,
          'Manage the documents students can request.',
        ),
        (
          'Purposes',
          'clearance_purposes',
          Icons.flag_outlined,
          'Manage the reasons for requesting documents.',
        ),
        (
          'Terms and privacy text',
          'consent',
          Icons.privacy_tip_outlined,
          'Publish the terms and privacy notice students accept.',
        ),
      ],
      'Rules': [
        (
          'Hold types',
          'hold_types',
          Icons.pause_circle_outline,
          'Manage unresolved requirements and academic details.',
        ),
        (
          'Allowed email domains',
          'domains',
          Icons.alternate_email,
          'Set email domains and the student email policy.',
        ),
        (
          'Settings',
          'settings',
          Icons.settings_outlined,
          'Configure approval PINs, inactivity and delegation rules.',
        ),
      ],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final group in groups.entries) ...[
          SectionHeader(title: group.key, compact: true),
          const SizedBox(height: 16),
          ResponsiveGrid(
            children: [
              for (final item in group.value)
                Material(
                  color: AppTheme.canvas,
                  shape: AppTheme.setupCardShape,
                  child: InkWell(
                    customBorder: AppTheme.setupCardShape,
                    hoverColor: AppTheme.surfaceSoft,
                    onTap: () => context.push('/admin/setup/${item.$2}'),
                    child: Padding(
                      padding: AppTheme.cardPadding,
                      child: Row(
                        children: [
                          Icon(item.$3),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.$1, style: AppTheme.listRowTitle),
                                const SizedBox(height: 6),
                                Text(
                                  item.$4,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.requestMetadata,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ],
    );
  }
}

class RequestSetupEditor extends ConsumerStatefulWidget {
  const RequestSetupEditor({
    super.key,
    required this.title,
    required this.table,
  });
  final String title, table;
  @override
  ConsumerState<RequestSetupEditor> createState() => _RequestSetupEditorState();
}

class _RequestSetupEditorState extends ConsumerState<RequestSetupEditor> {
  final _form = GlobalKey<FormState>();
  final _label = TextEditingController(),
      _order = TextEditingController(text: '0');
  final _version = TextEditingController(),
      _terms = TextEditingController(),
      _privacy = TextEditingController();
  List<Map<String, dynamic>> _rows = [];
  String? _id, _error, _publishedVersion;
  bool _active = true,
      _other = false,
      _busy = false,
      _loading = true,
      _dirty = false;
  bool get _consent => widget.table == 'consent';
  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    for (final c in [_label, _order, _version, _terms, _privacy]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final db = ref.read(supabaseClientProvider)!;
      if (_consent) {
        final current = await db
            .from('app_settings')
            .select('value')
            .eq('key', 'current_consent_version')
            .single();
        final version = current['value'] as String;
        final texts = await db
            .from('app_settings')
            .select('value')
            .eq('key', 'consent_texts:$version')
            .single();
        if (!mounted) return;
        _publishedVersion = version;
        _terms.text = texts['value']['terms'] as String;
        _privacy.text = texts['value']['privacy'] as String;
      } else {
        final rows = await db
            .from(widget.table)
            .select()
            .order('sort_order')
            .order('id');
        if (!mounted) return;
        _rows = rows;
        _id = null;
        _label.clear();
        _order.text = '0';
        _active = true;
        _other = false;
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
          _error = 'Could not load settings. Check your connection and retry.';
        });
      }
    }
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final confirmed = await showAppConfirmDialog(
      context,
      title: _consent ? 'Publish new consent text?' : 'Save option?',
      message: _consent
          ? 'Publish both texts under a new version? Earlier accepted versions remain unchanged.'
          : 'Save this option for future selections? Existing request labels are kept.',
      confirmLabel: _consent ? 'Publish' : 'Save',
    );
    if (!mounted) return;
    if (!confirmed) {
      setState(() => _busy = false);
      return;
    }
    try {
      final db = ref.read(supabaseClientProvider)!;
      if (_consent) {
        await db.rpc(
          'publish_request_consent',
          params: {
            'p_version': _version.text.trim(),
            'p_terms': _terms.text.trim(),
            'p_privacy': _privacy.text.trim(),
            'p_expected_version': _publishedVersion,
          },
        );
        _version.clear();
      } else {
        final values = <String, dynamic>{
          'label': _label.text.trim(),
          'sort_order': int.parse(_order.text),
          'is_active': _active,
          if (widget.table == 'clearance_purposes')
            'requires_other_text': _other,
        };
        if (_id == null) {
          await db.from(widget.table).insert(values);
        } else {
          await db.from(widget.table).update(values).eq('id', _id!);
        }
        _id = null;
        _label.clear();
        _order.text = '0';
        _active = true;
        _other = false;
      }
      _dirty = false;
      ref.invalidate(requestChoicesProvider);
      await _load();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not save. Use a new consent version and check your Admin access or connection.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AccountScaffold(
    title: widget.title,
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
              message: 'Reload the saved settings and discard unsaved input?',
              confirmLabel: 'Discard',
              destructive: true,
            )) {
          return;
        }
        _dirty = false;
        await _load();
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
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
                  children: setupFormFields(context, [
                    if (_loading) const LinearProgressIndicator(),
                    if (_error != null) ...[
                      InlineMessage(_error!, isError: true),
                      AppTextButton(
                        onPressed: _busy ? null : _load,
                        child: const Text('Retry'),
                      ),
                    ],
                    if (_consent) ...[
                      Text(
                        'Published version: ${_publishedVersion ?? "Loading"}',
                      ),
                      AppTextField(
                        controller: _version,
                        onChanged: (_) => _dirty = true,
                        enabled: !_busy,
                        label: 'New version',
                        maxLength: 50,
                        validator: (v) =>
                            (v?.trim().isEmpty ?? true) ||
                                v!.trim() == _publishedVersion
                            ? 'Enter a new version.'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      AppTextField(
                        controller: _terms,
                        onChanged: (_) => _dirty = true,
                        enabled: !_busy,
                        label: 'Terms and conditions',
                        maxLines: 8,
                        validator: (v) =>
                            (v?.trim().isEmpty ?? true) ? 'Enter terms.' : null,
                      ),
                      const SizedBox(height: 12),
                      AppTextField(
                        controller: _privacy,
                        onChanged: (_) => _dirty = true,
                        enabled: !_busy,
                        label: 'Privacy notice',
                        maxLines: 8,
                        validator: (v) => (v?.trim().isEmpty ?? true)
                            ? 'Enter the privacy notice.'
                            : null,
                      ),
                    ] else ...[
                      for (final row in _rows)
                        ListTile(
                          title: Text(row['label'] as String),
                          subtitle: Text(
                            row['is_active'] == true ? 'Active' : 'Inactive',
                          ),
                          onTap: _busy
                              ? null
                              : () async {
                                  if (_dirty &&
                                      !await showAppConfirmDialog(
                                        context,
                                        title: 'Discard changes?',
                                        message:
                                            'Discard unsaved edits and open this option?',
                                        confirmLabel: 'Discard',
                                        destructive: true,
                                      )) {
                                    return;
                                  }
                                  if (!mounted) return;
                                  setState(() {
                                    _id = row['id'] as String;
                                    _label.text = row['label'] as String;
                                    _order.text = row['sort_order'].toString();
                                    _active = row['is_active'] == true;
                                    _other = row['requires_other_text'] == true;
                                    _dirty = false;
                                  });
                                },
                        ),
                      const SizedBox(height: 24),
                      if (_id != null)
                        AppTextButton(
                          onPressed: _busy
                              ? null
                              : () async {
                                  if (_dirty &&
                                      !await showAppConfirmDialog(
                                        context,
                                        title: 'Discard changes?',
                                        message:
                                            'Discard this edit and add a new option?',
                                        confirmLabel: 'Discard',
                                        destructive: true,
                                      )) {
                                    return;
                                  }
                                  if (!mounted) return;
                                  setState(() {
                                    _id = null;
                                    _label.clear();
                                    _order.text = '0';
                                    _active = true;
                                    _other = false;
                                    _dirty = false;
                                  });
                                },
                          child: const Text('Add new option'),
                        ),
                      SectionHeader(
                        title: _id == null ? 'Add option' : 'Edit option',
                        compact: true,
                      ),
                      AppTextField(
                        controller: _label,
                        onChanged: (_) => _dirty = true,
                        enabled: !_busy,
                        label: 'Label',
                        maxLength: 200,
                        validator: (v) => (v?.trim().isEmpty ?? true)
                            ? 'Enter a label.'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      AppTextField(
                        controller: _order,
                        onChanged: (_) => _dirty = true,
                        enabled: !_busy,
                        label: 'Display order',
                        keyboardType: TextInputType.number,
                        validator: (v) => int.tryParse(v ?? '') == null
                            ? 'Enter a whole number.'
                            : null,
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Active'),
                        value: _active,
                        onChanged: _busy
                            ? null
                            : (v) => setState(() {
                                _active = v;
                                _dirty = true;
                              }),
                      ),
                      if (widget.table == 'clearance_purposes')
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Requires Other text'),
                          value: _other,
                          onChanged: _busy
                              ? null
                              : (v) => setState(() {
                                  _other = v;
                                  _dirty = true;
                                }),
                        ),
                    ],
                    const SizedBox(height: 24),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: PrimaryButton(
                        fullWidth: sizeClass(context) != AppSizeClass.expanded,
                        label: _busy
                            ? 'Saving...'
                            : _consent
                            ? 'Publish new version'
                            : 'Save option',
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
