import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_controller.dart';
import 'account_scaffold.dart';
import 'section_card.dart';

class ProfileHome extends ConsumerWidget {
  const ProfileHome({super.key, required this.title});
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(authControllerProvider).profile;
    return AccountScaffold(
      title: title,
      actions: [
        IconButton(
          tooltip: 'Refresh account',
          icon: const Icon(Icons.refresh),
          onPressed: () => ref.read(authControllerProvider.notifier).refresh(),
        ),
      ],
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: SectionCard(
          title: profile == null ? 'Welcome' : 'Welcome, ${profile.fullName}',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Signed in as ${profile?.role.label ?? 'staff'}.'),
              if (profile?.positionName != null) ...[
                const SizedBox(height: 12),
                Text('Position: ${profile!.positionName}'),
              ],
              if (profile?.departmentName != null) ...[
                const SizedBox(height: 12),
                Text('Department: ${profile!.departmentName}'),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
