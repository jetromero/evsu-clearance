import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../auth/domain/staff_profile.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/app_confirm_dialog.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/loading_skeleton.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/secondary_button.dart';
import '../../core/widgets/section_header.dart';
import '../../core/widgets/status_badge.dart';
import '../data/admin_repository.dart';

class AdminHomeScreen extends ConsumerStatefulWidget {
  const AdminHomeScreen({super.key});
  @override
  ConsumerState<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends ConsumerState<AdminHomeScreen> {
  int _page = 0;
  final _busyIds = <String>{};
  final _resettingIds = <String>{};
  bool _confirming = false;
  bool _extendCreateButton = true;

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
          const SnackBar(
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
        ).showSnackBar(SnackBar(content: Text(userMessage(error))));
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
          SnackBar(
            content: Text('Account ${active ? 'reactivated' : 'deactivated'}.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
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
        ref.invalidate(staffPageProvider(_page));
        setState(() => _busyIds.remove(profile.id));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(staffPageProvider(_page));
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
          onRefresh: () async {
            ref.invalidate(staffPageProvider(_page));
            try {
              await ref.read(staffPageProvider(_page).future);
            } catch (_) {
              // The list displays the error and retry action.
            }
          },
          child: ListView(
            padding: AppTheme.screenPadding,
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              const SectionHeader(
                title: 'Staff accounts',
                subtitle: 'Manage signatory and Registrar access.',
              ),
              const SizedBox(height: 24),
              accounts.when(
                skipLoadingOnRefresh: false,
                loading: () =>
                    const LoadingSkeleton(label: 'Loading staff accounts'),
                error: (error, _) => Column(
                  children: [
                    InlineMessage(userMessage(error), isError: true),
                    PrimaryButton(
                      label: 'Try again',
                      onPressed: () => ref.invalidate(staffPageProvider(_page)),
                    ),
                  ],
                ),
                data: (staff) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (staff.isEmpty)
                      const EmptyState(
                        title: 'No staff accounts on this page.',
                        icon: Icons.people_outline,
                      ),
                    for (final profile in staff) ...[
                      _StaffCard(
                        profile: profile,
                        busy: _busyIds.contains(profile.id),
                        resetting: _resettingIds.contains(profile.id),
                        onToggle: () => _setActive(profile, !profile.isActive),
                        onReset: () => _sendReset(profile),
                      ),
                      const SizedBox(height: 16),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: TextButton(
                            onPressed: _page == 0
                                ? null
                                : () => setState(() => _page--),
                            child: const Text('Previous'),
                          ),
                        ),
                        Text('Page ${_page + 1}'),
                        Expanded(
                          child: TextButton(
                            onPressed: staff.length < staffPageSize
                                ? null
                                : () => setState(() => _page++),
                            child: const Text('Next'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              // Leave room for the floating create action above the last row.
              const SizedBox(height: 80),
            ],
          ),
        ),
      ),
    );
  }
}

class _StaffCard extends StatelessWidget {
  const _StaffCard({
    required this.profile,
    required this.busy,
    required this.resetting,
    required this.onToggle,
    required this.onReset,
  });
  final StaffProfile profile;
  final bool busy;
  final bool resetting;
  final VoidCallback onToggle;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      title: profile.fullName,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(profile.email),
          const SizedBox(height: 8),
          Text(profile.role.label),
          if (profile.role == StaffRole.staff)
            Text(profile.positionName ?? 'No position assigned'),
          if (profile.departmentName != null) Text(profile.departmentName!),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              StatusBadge(
                status: profile.isActive
                    ? ClearanceStatus.approved
                    : ClearanceStatus.notReached,
                icon: profile.isActive
                    ? Icons.check_circle_outline
                    : Icons.block,
                label: profile.isActive ? 'Active' : 'Inactive',
              ),
              if (profile.mustChangePassword)
                const Chip(
                  avatar: Icon(Icons.lock_outline),
                  label: Text('Password setup required'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          PrimaryButton(
            isLoading: busy && !resetting,
            label: busy && !resetting
                ? 'Updating…'
                : profile.isActive
                ? 'Deactivate'
                : 'Reactivate',
            icon: profile.isActive
                ? Icons.person_off_outlined
                : Icons.person_outline,
            onPressed: busy ? null : onToggle,
          ),
          const SizedBox(height: 8),
          SecondaryButton(
            onPressed: busy || !profile.isActive ? null : onReset,
            icon: Icons.mark_email_read_outlined,
            isLoading: resetting,
            label: resetting
                ? 'Sending email...'
                : 'Reset password / resend invite',
          ),
          if (!profile.isActive)
            const Text('Reactivate this account before sending a reset email.'),
        ],
      ),
    );
  }
}
