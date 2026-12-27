import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_theme.dart';
import '../widgets/app_icon_button.dart';
import '../widgets/empty_state.dart';
import '../widgets/secondary_button.dart';

class NotFoundScreen extends StatelessWidget {
  const NotFoundScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: AppIconButton(
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back),
        onPressed: () => context.canPop() ? context.pop() : context.go('/'),
      ),
    ),
    body: Center(
      child: Padding(
        padding: AppTheme.screenPadding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const EmptyState(
              title: 'Page not found',
              message: 'This link may have changed. Return Home to continue.',
              icon: Icons.search_off,
            ),
            SecondaryButton(
              label: 'Go to Home',
              onPressed: () => context.go('/'),
            ),
          ],
        ),
      ),
    ),
  );
}
