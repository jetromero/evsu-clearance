import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/account_scaffold.dart';
import '../../core/widgets/empty_state.dart';

class StaffHistoryScreen extends StatelessWidget {
  const StaffHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) => const AccountScaffold(
    title: 'History',
    isRoleTab: true,
    child: SingleChildScrollView(
      padding: AppTheme.screenPadding,
      child: EmptyState(
        title: 'History is not available yet',
        message: 'Past signatory decisions cannot be viewed here yet.',
        icon: Icons.history,
      ),
    ),
  );
}
