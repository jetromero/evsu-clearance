import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/primary_button.dart';
import '../application/auth_controller.dart';

class AccessScreen extends ConsumerWidget {
  const AccessScreen({super.key, this.loading = false});
  final bool loading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(authControllerProvider);
    return AccountScaffold(
      title: loading ? 'Checking access' : 'Account access',
      showSignOut: !loading,
      child: loading
          ? const Center(
              child: CircularProgressIndicator(
                semanticsLabel: 'Checking account access',
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  InlineMessage(
                    state.message ?? 'Your account cannot be opened.',
                    isError: true,
                  ),
                  const SizedBox(height: 16),
                  PrimaryButton(
                    label: 'Check again',
                    icon: Icons.refresh,
                    onPressed: () =>
                        ref.read(authControllerProvider.notifier).refresh(),
                  ),
                ],
              ),
            ),
    );
  }
}
