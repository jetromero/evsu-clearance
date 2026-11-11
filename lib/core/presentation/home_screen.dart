import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/design_widgets.dart';
import '../widgets/evsu_logo.dart';
import '../widgets/secondary_button.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.setupMessage});
  final String? setupMessage;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: SingleChildScrollView(
        padding: AppTheme.screenPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 32),
            const Center(child: EvsuLogo(size: 80)),
            const SizedBox(height: 24),
            Text(
              'EVSU Ormoc Student Clearance',
              textAlign: TextAlign.center,
              style: AppTheme.display,
            ),
            const SizedBox(height: 12),
            Text(
              'Eastern Visayas State University\nOrmoc City Campus',
              textAlign: TextAlign.center,
              style: AppTheme.requestProgram,
            ),
            const SizedBox(height: 32),
            CalloutCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Welcome', style: AppTheme.calloutTitle),
                  const SizedBox(height: 8),
                  Text(
                    'Choose how you would like to continue.',
                    style: AppTheme.calloutBody,
                  ),
                  const SizedBox(height: 24),
                  SecondaryButton(
                    label: "I'm a Student",
                    icon: Icons.school_outlined,
                    onPressed: () => context.push('/student/request'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SecondaryButton(
              label: 'Check Status',
              icon: Icons.fact_check_outlined,
              onPressed: () => context.push('/student/status'),
            ),
            const SizedBox(height: 8),
            AppTextButton(
              onPressed: () => context.push('/auth/login'),
              child: const Text('Staff Login'),
            ),
            const SizedBox(height: 12),
            Text(
              'Staff, Registrar, and Admin use Staff Login.',
              textAlign: TextAlign.center,
              style: AppTheme.requestProgram,
            ),
            if (setupMessage != null) ...[
              const SizedBox(height: 16),
              AppCard(
                child: Text(setupMessage!, style: AppTheme.requestProgram),
              ),
            ],
            const SizedBox(height: 32),
          ],
        ),
      ),
    ),
  );
}
