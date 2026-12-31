import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/design_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../auth/domain/staff_profile.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/app_confirm_dialog.dart';
import '../../core/widgets/compact_list_row.dart';
import '../../profile/presentation/staff_photo_avatar.dart';
import '../../profile/data/profile_photo_repository.dart';
import '../../auth/application/auth_controller.dart';
import '../../core/widgets/list_filter_chips.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/loading_skeleton.dart';
import '../../core/widgets/secondary_button.dart';
import '../../core/widgets/section_header.dart';
import '../../core/widgets/status_badge.dart';
import '../data/admin_repository.dart';
import 'staff_directory.dart';
import 'change_staff_email_sheet.dart';

class AdminHomeScreen extends ConsumerStatefulWidget {
  const AdminHomeScreen({super.key});
  @override
  ConsumerState<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends ConsumerState<AdminHomeScreen> {
  int _page = 0;
  final _search = TextEditingController();
  StaffFilter _filter = StaffFilter.all;
  bool _sheetOpen = false;

  @override
  void initState() {
    super.initState();
    // Keep the directory fresh while a create screen covers this tab. This
    // avoids refreshing paused dependencies during the return transition.
    ref.listenManual(staffDirectoryProvider, (_, _) {});
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(staffPageProvider);
    try {
      await ref.read(staffDirectoryProvider.future);
    } catch (_) {
      // The list keeps its inline error and Retry action.
    }
  }

  Future<void> _showActions(StaffProfile profile) async {
    if (_sheetOpen || _confirming || _busyIds.isNotEmpty) return;
    _sheetOpen = true;
    final action = await showAppBottomSheet<_StaffAction>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: AppTheme.screenPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  StaffPhotoAvatar(profile: profile),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      profile.fullName,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(profile.email),
              Text(profile.role.label, style: AppTheme.requestProgram),
              if (profile.role == StaffRole.staff)
                Text(
                  profile.positionName ?? 'No position assigned',
                  style: AppTheme.requestProgram,
                ),
              if (profile.departmentName != null)
                Text(profile.departmentName!, style: AppTheme.requestProgram),
              if (profile.mustChangePassword)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text('Password setup required'),
                ),
              const SizedBox(height: 24),
              ListTile(
                leading: Icon(
                  profile.isActive
                      ? Icons.person_off_outlined
                      : Icons.person_outline,
                  color: profile.isActive ? AppTheme.destructive : null,
                ),
                title: Text(
                  profile.isActive ? 'Deactivate' : 'Reactivate',
                  style: profile.isActive ? AppTheme.destructiveAction : null,
                ),
                onTap: () => Navigator.pop(context, _StaffAction.toggle),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.mark_email_read_outlined),
                title: const Text('Reset password / resend invite'),
                enabled: profile.isActive,
                onTap: profile.isActive
                    ? () => Navigator.pop(context, _StaffAction.reset)
                    : null,
              ),
              ListTile(
                leading: const Icon(Icons.alternate_email),
                title: const Text('Change email'),
                onTap: () => Navigator.pop(context, _StaffAction.changeEmail),
              ),
              if (!profile.isActive)
                Text(
                  'Reactivate this account before sending a reset email.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.swap_horiz),
                title: const Text('Reassign position'),
                enabled: profile.role == StaffRole.staff,
                onTap: profile.role == StaffRole.staff
                    ? () => Navigator.pop(context, _StaffAction.reassign)
                    : null,
              ),
              if (profile.photoPath != null)
                ListTile(
                  leading: const Icon(Icons.hide_image_outlined),
                  title: const Text('Remove photo'),
                  onTap: () => Navigator.pop(context, _StaffAction.removePhoto),
                ),
            ],
          ),
        ),
      ),
    );
    _sheetOpen = false;
    if (!mounted || action == null) return;
    switch (action) {
      case _StaffAction.toggle:
        await _setActive(profile, !profile.isActive);
      case _StaffAction.reset:
        await _sendReset(profile);
      case _StaffAction.reassign:
        context.go('/admin/setup/positions');
      case _StaffAction.removePhoto:
        await _removePhoto(profile);
      case _StaffAction.changeEmail:
        _sheetOpen = true;
        final changed = await showAppBottomSheet<bool>(
          context: context,
          useRootNavigator: true,
          isScrollControlled: true,
          isDismissible: false,
          enableDrag: false,
          builder: (_) => ChangeStaffEmailSheet(profile: profile),
        );
        _sheetOpen = false;
        if (changed == true && mounted) {
          ref.invalidate(staffPageProvider);
          ScaffoldMessenger.of(context).showSnackBar(
            const AppSnackbar(
              content: Text(
                'Email changed. The staff member must sign in again. A notice is queued for their old email.',
              ),
            ),
          );
        }
    }
  }

  final _busyIds = <String>{};
  final _resettingIds = <String>{};
  bool _confirming = false;
  bool _extendCreateButton = true;

  Future<void> _removePhoto(StaffProfile profile) async {
    if (_confirming || _busyIds.isNotEmpty || profile.photoPath == null) return;
    _confirming = true;
    final accepted = await showAppConfirmDialog(
      context,
      title: 'Remove profile photo?',
      message:
          'Remove the photo for ${profile.fullName}? They can add a new one from Profile.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    _confirming = false;
    if (!accepted || !mounted) return;
    setState(() => _busyIds.add(profile.id));
    try {
      await ref
          .read(profilePhotoRepositoryProvider)
          .remove(profile.id, profile.photoPath!);
      ref.invalidate(profilePhotoUrlProvider(profile.photoPath!));
      ref.invalidate(staffPageProvider);
      await ref.read(authControllerProvider.notifier).refresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          AppSnackbar(
            content: Text(userMessage(error)),
            action: SnackBarAction(
              label: 'Retry',
              onPressed: () => _removePhoto(profile),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busyIds.remove(profile.id));
    }
  }

  Future<void> _sendReset(StaffProfile profile) async {
    if (_confirming || _busyIds.contains(profile.id) || !profile.isActive) {
      return;
    }
    _confirming = true;
    final accepted = await showAppConfirmDialog(
      context,
      title: 'Send password setup email?',
      message:
          'Send a fresh reset link to ${profile.email}? Their password changes only after they set a new one.',
      confirmLabel: 'Send email',
    );
    _confirming = false;
    if (!accepted || !mounted) return;
    setState(() {
      _busyIds.add(profile.id);
      _resettingIds.add(profile.id);
    });
    try {
      await ref.read(adminRepositoryProvider).sendPasswordReset(profile.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const AppSnackbar(
            content: Text(
              'Reset email requested. Ask the staff member to check their inbox and spam folder.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(AppSnackbar(content: Text(userMessage(error))));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busyIds.remove(profile.id);
          _resettingIds.remove(profile.id);
        });
      }
    }
  }

  Future<void> _setActive(
    StaffProfile profile,
    bool active, {
    bool confirm = true,
  }) async {
    if (_confirming || _busyIds.contains(profile.id)) return;
    if (confirm) {
      _confirming = true;
      final accepted = await showAppConfirmDialog(
        context,
        title: '${active ? 'Reactivate' : 'Deactivate'} account?',
        message: active
            ? '${profile.fullName} will be able to sign in again. Any required first-login password change will still apply.'
            : '${profile.fullName} will lose access to the app. Their earlier clearance decisions will be kept.',
        confirmLabel: active ? 'Reactivate' : 'Deactivate',
        destructive: !active,
      );
      _confirming = false;
      if (!accepted || !mounted) return;
    }
    setState(() => _busyIds.add(profile.id));
    try {
      await ref.read(adminRepositoryProvider).setActive(profile.id, active);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          AppSnackbar(
            content: Text('Account ${active ? 'reactivated' : 'deactivated'}.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          AppSnackbar(
            content: Text(userMessage(error)),
            action: SnackBarAction(
              label: 'Retry',
              onPressed: () => _setActive(profile, active, confirm: false),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        ref.invalidate(staffPageProvider);
        setState(() => _busyIds.remove(profile.id));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(staffDirectoryProvider);
    return AccountScaffold(
      title: 'Staff',
      isRoleTab: true,
      busy: _busyIds.isNotEmpty,
      floatingActionButton: FloatingActionButton.extended(
        tooltip: 'Create staff account',
        isExtended: _extendCreateButton,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Create staff account'),
        onPressed: _busyIds.isNotEmpty
            ? null
            : () => context.push('/admin/create'),
      ),
      child: NotificationListener<UserScrollNotification>(
        onNotification: (notification) {
          if (notification.depth != 0) return false;
          if (notification.direction == ScrollDirection.idle) return false;
          final extended = notification.direction != ScrollDirection.reverse;
          if (extended != _extendCreateButton) {
            setState(() => _extendCreateButton = extended);
          }
          return false;
        },
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: AppTheme.screenPadding,
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              const SectionHeader(
                title: 'Staff accounts',
                subtitle: 'Manage signatory and Registrar access.',
              ),
              const SizedBox(height: 24),
              SearchField(
                controller: _search,
                hint: sizeClass(context) == AppSizeClass.expanded
                    ? 'Search name or email'
                    : null,
                onChanged: (_) => setState(() => _page = 0),
              ),
              const SizedBox(height: 12),
              ListFilterChips(
                options: const {
                  StaffFilter.all: 'All',
                  StaffFilter.signatories: 'Signatories',
                  StaffFilter.registrar: 'Registrar',
                  StaffFilter.inactive: 'Inactive',
                },
                value: _filter,
                onChanged: (value) => setState(() {
                  _filter = value;
                  _page = 0;
                }),
              ),
              const SizedBox(height: 12),
              accounts.when(
                skipLoadingOnRefresh: true,
                loading: () =>
                    const LoadingSkeleton(label: 'Loading staff accounts'),
                error: (error, _) => Column(
                  children: [
                    InlineMessage(userMessage(error), isError: true),
                    SecondaryButton(label: 'Try again', onPressed: _refresh),
                  ],
                ),
                data: _staffList,
              ),
              // Leave room for the floating create action above the last row.
              const SizedBox(height: 80),
            ],
          ),
        ),
      ),
    );
  }

  Widget _staffList(List<StaffProfile> staff) {
    final filtered = filterStaff(staff, _search.text, _filter);
    final lastPage = filtered.isEmpty
        ? 0
        : (filtered.length - 1) ~/ staffPageSize;
    final page = _page.clamp(0, lastPage);
    final visible = filtered.skip(page * staffPageSize).take(staffPageSize);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (filtered.isEmpty &&
            sizeClass(context) != AppSizeClass.expanded) ...[
          EmptyState(
            title: staff.isEmpty
                ? 'No staff accounts yet'
                : 'No matching staff',
            message: staff.isEmpty
                ? 'Create an account to get started.'
                : 'Try a different name, email, position, or filter.',
            icon: Icons.people_outline,
          ),
          if (staff.isNotEmpty)
            SecondaryButton(
              label: 'Clear search and filters',
              onPressed: () => setState(() {
                _search.clear();
                _filter = StaffFilter.all;
                _page = 0;
              }),
            ),
        ],
        if (sizeClass(context) == AppSizeClass.expanded)
          AppDataTable(
            headers: const ['Name', 'Email', 'Position', 'Status'],
            emptyMessage: staff.isEmpty
                ? 'No staff accounts yet'
                : 'No matching staff',
            rows: [
              for (final p in visible)
                [
                  p.fullName,
                  p.email,
                  p.positionName ?? p.role.label,
                  p.isActive ? 'Active' : 'Inactive',
                ],
            ],
            onTap: (i) {
              if (_busyIds.isEmpty) {
                _showActions(visible.elementAt(i));
              }
            },
            onMore: (i) {
              if (_busyIds.isEmpty) _showActions(visible.elementAt(i));
            },
            cellBuilder: (i, column) {
              final p = visible.elementAt(i);
              if (column == 3) {
                return StatusIndicator(
                  status: p.isActive ? 'completed' : 'not_reached',
                  label: p.isActive ? 'Active' : 'Inactive',
                );
              }
              return Tooltip(
                message: [
                  p.fullName,
                  p.email,
                  p.positionName ?? p.role.label,
                ][column],
                child: Text(
                  [p.fullName, p.email, p.positionName ?? p.role.label][column],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              );
            },
          )
        else
          for (final profile in visible) ...[
            CompactListRow(
              name: profile.fullName,
              avatar: StaffPhotoAvatar(profile: profile),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    profile.email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    profile.role == StaffRole.staff
                        ? profile.positionName ?? 'No position assigned'
                        : profile.role.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
              trailing: _busyIds.contains(profile.id)
                  ? SizedBox.square(
                      dimension: AppTheme.buttonIconSize,
                      child: Semantics(
                        label: _resettingIds.contains(profile.id)
                            ? 'Sending email...'
                            : 'Updating account...',
                        child: const CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : StatusBadge(
                      status: profile.isActive
                          ? ClearanceStatus.approved
                          : ClearanceStatus.notReached,
                      icon: profile.isActive
                          ? Icons.check_circle_outline
                          : Icons.block,
                      label: profile.isActive ? 'Active' : 'Inactive',
                    ),
              onTap: _busyIds.isNotEmpty ? null : () => _showActions(profile),
            ),
            const SizedBox(height: 8),
          ],
        if (lastPage > 0)
          Row(
            children: [
              Expanded(
                child: AppTextButton(
                  onPressed: page == 0
                      ? null
                      : () => setState(() => _page = page - 1),
                  child: const Text('Previous'),
                ),
              ),
              Text('Page ${page + 1}'),
              Expanded(
                child: AppTextButton(
                  onPressed: page == lastPage
                      ? null
                      : () => setState(() => _page = page + 1),
                  child: const Text('Next'),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

enum _StaffAction { toggle, reset, reassign, removePhoto, changeEmail }
