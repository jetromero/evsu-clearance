import '../../auth/application/auth_controller.dart';
import '../../core/config/supabase_provider.dart';
import '../../core/widgets/responsive_layout.dart';
import 'setup_form_layout.dart';
import '../../core/utils/app_haptics.dart';
import '../../core/widgets/design_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/domain/staff_profile.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/app_confirm_dialog.dart';
import '../../core/widgets/app_select_field.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/loading_skeleton.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/secondary_button.dart';
import '../../core/widgets/section_header.dart';
import '../data/admin_repository.dart';

final setupStepsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
      final access = ref.watch(
        authControllerProvider.select(
          (s) => (
            s.status,
            s.profile?.id,
            s.profile?.isActive,
            s.isRecovery,
            s.profile?.mustChangePassword,
            s.profile?.role,
          ),
        ),
      );
      if (access.$1 != AccessStatus.ready ||
          access.$2 == null ||
          access.$3 != true ||
          access.$4 ||
          access.$5 != false ||
          access.$6 != StaffRole.admin) {
        throw const AppException('Sign in to view the configured step order.');
      }
      ref.keepAlive();
      return await ref
          .watch(supabaseClientProvider)!
          .from('clearance_steps')
          .select('student_type_code,step_order,positions(name)')
          .order('student_type_code')
          .order('step_order');
    });

class ReassignPositionScreen extends ConsumerStatefulWidget {
  const ReassignPositionScreen({super.key, this.isRoleTab = false});
  final bool isRoleTab;

  @override
  ConsumerState<ReassignPositionScreen> createState() =>
      _ReassignPositionState();
}

class _ReassignPositionState extends ConsumerState<ReassignPositionScreen> {
  final _form = GlobalKey<FormState>();
  String? _position, _department, _staff, _error;
  bool _busy = false, _confirming = false;
  bool get _blocked => _busy || _confirming;

  @override
  void initState() {
    super.initState();
    // Existing data paints immediately on a repeat visit. Revalidate without
    // replacing it with loading skeletons (AsyncValue.when retains cached data).
    if (ref.read(accountOptionsProvider).hasValue) {
      Future.microtask(() {
        if (mounted) _refresh();
      });
    }
  }

  Future<void> _refresh() async {
    if (_blocked) return;
    ref.invalidate(setupStepsProvider);
    ref.invalidate(accountOptionsProvider);
    ref.invalidate(reassignmentStaffProvider);
    try {
      await Future.wait([
        ref.read(accountOptionsProvider.future),
        ref.read(reassignmentStaffProvider.future),
      ]);
    } catch (_) {
      // Provider error states below show the retry action.
    }
  }

  Future<void> _save(DirectoryOption office, StaffProfile replacement) async {
    if (_blocked) return;
    FocusScope.of(context).unfocus();
    final invalid = _form.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      await Scrollable.ensureVisible(invalid.first.context);
      return;
    }
    setState(() => _confirming = true);
    final accepted = await showAppConfirmDialog(
      context,
      title: 'Reassign position?',
      message:
          '${replacement.fullName} will handle ${office.name}${office.departmentScoped ? ' for the selected department' : ' for the campus'}. '
          'Current holders will lose this position. '
          '${replacement.positionId != null && (replacement.positionId != office.id || (office.departmentScoped && replacement.departmentId != _department)) ? 'The replacement will leave ${replacement.positionName ?? 'their current position'}; assign someone else there if needed. ' : ''}'
          'Earlier clearance decisions will be kept.',
      confirmLabel: 'Reassign',
    );
    if (!mounted) return;
    setState(() => _confirming = false);
    if (!accepted) return;
    AppHaptics.lightImpact();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(adminRepositoryProvider)
          .reassignPosition(
            office.id,
            replacement.id,
            office.departmentScoped ? _department : null,
          );
      if (!mounted) return;
      ref.invalidate(staffPageProvider);
      ref.invalidate(reassignmentStaffProvider);
      setState(() {
        _position = null;
        _department = null;
        _staff = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const AppSnackbar(
          content: Text(
            'Position reassigned. Pending requests now go to the new signatory.',
          ),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = userMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _failed(Object error) => Column(
    children: [
      InlineMessage(userMessage(error), isError: true),
      SecondaryButton(label: 'Retry', onPressed: _refresh),
    ],
  );

  @override
  Widget build(BuildContext context) => AccountScaffold(
    title: 'Reassign position',
    isRoleTab: widget.isRoleTab,
    alwaysShowBack: true,
    backFallback: '/admin/setup',
    busy: _blocked,
    hasUnsavedChanges: () =>
        _position != null || _staff != null || _department != null,
    child: RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        key: const PageStorageKey('setup-positions'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: AppTheme.screenPadding,
        children: [
          ref
              .watch(setupStepsProvider)
              .when(
                loading: () => const LinearProgressIndicator(),
                error: (_, _) => TextButton(
                  onPressed: () => ref.invalidate(setupStepsProvider),
                  child: const Text('Retry step order'),
                ),
                data: (rows) => ExpansionTile(
                  title: const Text('Configured step order'),
                  children: [
                    for (final r in rows)
                      ListTile(
                        title: Text(
                          '${r['step_order']}. ${r['positions']['name']}',
                        ),
                        subtitle: Text('${r['student_type_code']}'),
                      ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
          const SizedBox(height: 24),
          const SectionHeader(
            title: 'Position handover',
            subtitle:
                'Choose the office and the staff member who will handle its requests.',
          ),
          const SizedBox(height: 24),
          ref
              .watch(accountOptionsProvider)
              .when(
                loading: () =>
                    const LoadingSkeleton(label: 'Loading positions'),
                error: (error, _) => _failed(error),
                data: (options) => ref
                    .watch(reassignmentStaffProvider)
                    .when(
                      loading: () =>
                          const LoadingSkeleton(label: 'Loading staff'),
                      error: (error, _) => _failed(error),
                      data: (staff) => _fields(options, staff),
                    ),
              ),
        ],
      ),
    ),
  );

  Widget _fields(AccountOptions options, List<StaffProfile> staff) {
    final office = options.positions
        .where((p) => p.id == _position)
        .firstOrNull;
    final holders = staff.where(
      (p) =>
          p.positionId == _position &&
          (office?.departmentScoped != true || p.departmentId == _department),
    );
    final candidates = staff
        .where(
          (p) =>
              p.isActive &&
              !p.mustChangePassword &&
              !(p.positionId == _position &&
                  (office?.departmentScoped != true ||
                      p.departmentId == _department)),
        )
        .toList();
    final replacement = candidates.where((p) => p.id == _staff).firstOrNull;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: setupFormFields(context, [
          AppSelectField<String>(
            label: 'Position',
            initialValue: _position,
            options: options.positions
                .map((p) => AppSelectOption(value: p.id, label: p.name))
                .toList(),
            onChanged: _blocked
                ? null
                : (value) => setState(() {
                    _position = value;
                    _department = null;
                    _staff = null;
                  }),
            validator: (_) =>
                office == null ? 'Choose an active position.' : null,
          ),
          if (office?.departmentScoped == true) ...[
            const SizedBox(height: 12),
            AppSelectField<String>(
              label: 'Department',
              initialValue: _department,
              options: options.departments
                  .map((d) => AppSelectOption(value: d.id, label: d.name))
                  .toList(),
              onChanged: _blocked
                  ? null
                  : (value) => setState(() {
                      _department = value;
                      _staff = null;
                    }),
              validator: (_) =>
                  options.departments.any((d) => d.id == _department)
                  ? null
                  : 'Choose an active department.',
            ),
          ],
          if (office != null &&
              (!office.departmentScoped || _department != null)) ...[
            const SizedBox(height: 12),
            Text(
              'Current holders: ${holders.isEmpty ? 'None' : holders.map((p) => p.fullName).join(', ')}',
            ),
            const SizedBox(height: 12),
            AppSelectField<String>(
              label: 'New signatory',
              initialValue: _staff,
              options: candidates
                  .map(
                    (p) => AppSelectOption(
                      value: p.id,
                      label:
                          '${p.fullName} · ${p.email} · ${p.positionName ?? 'Unassigned'}',
                    ),
                  )
                  .toList(),
              onChanged: _blocked
                  ? null
                  : (value) => setState(() => _staff = value),
              validator: (_) =>
                  replacement == null ? 'Choose an available signatory.' : null,
            ),
            if (candidates.isEmpty)
              const InlineMessage(
                'No replacement is available. Create or reactivate a signatory account and have them finish password setup first.',
              ),
          ],
          if (_error != null) InlineMessage(_error!, isError: true),
          const SizedBox(height: 24),
          Align(
            alignment: Alignment.centerLeft,
            child: PrimaryButton(
              fullWidth: sizeClass(context) != AppSizeClass.expanded,
              label: _busy ? 'Reassigning...' : 'Reassign position',
              icon: Icons.swap_horiz,
              isLoading: _busy,
              onPressed: _blocked || office == null || replacement == null
                  ? null
                  : () => _save(office, replacement),
            ),
          ),
        ]),
      ),
    );
  }
}
