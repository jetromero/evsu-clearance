import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_theme.dart';
import '../widgets/app_card.dart';
import '../widgets/evsu_logo.dart';
import '../widgets/primary_button.dart';
import '../widgets/secondary_button.dart';
import '../widgets/section_header.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.setupMessage});

  final String? setupMessage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: const Padding(
          padding: EdgeInsets.all(8),
          child: EvsuLogo(size: 40),
        ),
        title: const Text('EVSU Ormoc'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: AppTheme.screenPadding,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 24),
                  const Center(child: EvsuLogo(size: 72)),
                  const SizedBox(height: 24),
                  const SectionHeader(
                    title: 'EVSU Ormoc Student Clearance',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Eastern Visayas State University\nOrmoc City Campus',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 24),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SectionHeader(title: 'Welcome', compact: true),
                      const SizedBox(height: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Choose how you would like to continue.',
                            style: theme.textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 24),
                          PrimaryButton(
                            label: "I'm a Student",
                            icon: Icons.school_outlined,
                            onPressed: () => context.push('/student/request'),
                          ),
                          const SizedBox(height: 12),
                          SecondaryButton(
                            label: 'Check Status',
                            icon: Icons.fact_check_outlined,
                            onPressed: () => context.push('/student/status'),
                          ),
                          const SizedBox(height: 12),
                          SecondaryButton(
                            label: 'Staff Login',
                            icon: Icons.badge_outlined,
                            onPressed: () => context.push('/auth/login'),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Staff, Registrar, and Admin use Staff Login.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (setupMessage != null) ...[
                    const SizedBox(height: 12),
                    AppCard(
                      child: Text(
                        setupMessage!,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
