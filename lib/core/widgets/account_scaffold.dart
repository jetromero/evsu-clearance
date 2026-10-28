import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_controller.dart';
import '../utils/app_error.dart';
import 'evsu_logo.dart';

class AccountScaffold extends ConsumerWidget {
  const AccountScaffold({
    super.key,
    required this.title,
    required this.child,
    this.showSignOut = true,
    this.actions = const [],
  });
  final String title;
  final Widget child;
  final bool showSignOut;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(
      title: Row(
        children: [
          const EvsuLogo(size: 32),
          const SizedBox(width: 10),
          Expanded(child: Text(title, overflow: TextOverflow.ellipsis)),
        ],
      ),
      actions: [
        ...actions,
        if (showSignOut)
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () async {
              try {
                await ref.read(authControllerProvider.notifier).signOut();
              } catch (error) {
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(userMessage(error))));
                }
              }
            },
          ),
      ],
    ),
    body: SafeArea(child: child),
  );
}
