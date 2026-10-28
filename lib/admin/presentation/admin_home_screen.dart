import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../auth/domain/staff_profile.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/section_card.dart';
import '../data/admin_repository.dart';

class AdminHomeScreen extends ConsumerStatefulWidget {
  const AdminHomeScreen({super.key});
  @override
  ConsumerState<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends ConsumerState<AdminHomeScreen> {
  int _page = 0;
  final _busyIds = <String>{};

  Future<void> _sendReset(StaffProfile profile) async {
    if (_busyIds.contains(profile.id) || !profile.isActive) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Send password setup email?'),
        content: Text(
          'Send a fresh reset link to ${profile.email}? They can use it to set their password, including if they lost their initial invitation or temporary password. Their password changes only after they set a new one.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Send email'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    setState(() => _busyIds.add(profile.id));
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
      if (mounted) setState(() => _busyIds.remove(profile.id));
    }
  }

  Future<void> _setActive(
    StaffProfile profile,
    bool active, {
    bool confirm = true,
  }) async {
    if (_busyIds.contains(profile.id)) return;
    if (confirm) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('${active ? 'Reactivate' : 'Deactivate'} account?'),
          content: Text(
            active
                ? '${profile.fullName} will be able to sign in again. Any required first-login password change will still apply.'
                : '${profile.fullName} will lose access to the app. Their earlier clearance decisions will be kept.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(active ? 'Reactivate' : 'Deactivate'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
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
      title: 'Admin home',
      actions: [
        IconButton(
          tooltip: 'Refresh staff list',
          icon: const Icon(Icons.refresh),
          onPressed: () => ref.invalidate(staffPageProvider(_page)),
        ),
      ],
      child: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(staffPageProvider(_page));
          await ref.read(staffPageProvider(_page).future);
        },
        child: ListView(
          padding: const EdgeInsets.all(24),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            Text(
              'Staff accounts',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            const Text('Manage signatory and Registrar access.'),
            const SizedBox(height: 24),
            PrimaryButton(
              label: 'Create staff account',
              icon: Icons.person_add_alt_1,
              onPressed: () => context.push('/admin/create'),
            ),
            const SizedBox(height: 24),
            accounts.when(
              loading: () => const Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Loading staff accounts',
                ),
              ),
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
                    const SectionCard(
                      child: Text('No staff accounts on this page.'),
                    ),
                  for (final profile in staff) ...[
                    _StaffCard(
                      profile: profile,
                      busy: _busyIds.contains(profile.id),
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
          ],
        ),
      ),
    );
  }
}

class _StaffCard extends StatelessWidget {
  const _StaffCard({
    required this.profile,
    required this.busy,
    required this.onToggle,
    required this.onReset,
  });
  final StaffProfile profile;
  final bool busy;
  final VoidCallback onToggle;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<ClearanceStatusColors>()!;
    final color = profile.isActive ? colors.approved : colors.notReached;
    return SectionCard(
      title: profile.fullName,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(profile.email),
          const SizedBox(height: 8),
          Text(profile.role.label),
          if (profile.positionName != null) Text(profile.positionName!),
          if (profile.departmentName != null) Text(profile.departmentName!),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              Chip(
                avatar: Icon(
                  profile.isActive ? Icons.check_circle_outline : Icons.block,
                  color: color,
                ),
                label: Text(profile.isActive ? 'Active' : 'Inactive'),
                labelStyle: Theme.of(
                  context,
                ).textTheme.labelLarge?.copyWith(color: color),
                backgroundColor: color.withValues(alpha: 0.10),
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
            label: busy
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
          OutlinedButton.icon(
            onPressed: busy || !profile.isActive ? null : onReset,
            icon: const Icon(Icons.mark_email_read_outlined),
            label: const Text('Reset password / resend invite'),
          ),
          if (!profile.isActive)
            const Text('Reactivate this account before sending a reset email.'),
        ],
      ),
    );
  }
}
