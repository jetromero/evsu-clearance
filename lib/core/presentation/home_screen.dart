import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../widgets/evsu_logo.dart';
import '../widgets/primary_button.dart';
import '../widgets/section_card.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.setupMessage});

  final String? setupMessage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: const Padding(
          padding: EdgeInsets.all(10),
          child: EvsuLogo(size: 40),
        ),
        title: const Text('EVSU Ormoc'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 24),
                  const Center(child: EvsuLogo(size: 112)),
                  const SizedBox(height: 24),
                  Text(
                    'EVSU Ormoc Student Clearance',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Eastern Visayas State University\nOrmoc City Campus',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 32),
                  SectionCard(
                    title: 'Welcome',
                    child: Column(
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
                        const SizedBox(height: 16),
                        PrimaryButton(
                          label: 'Check Status',
                          icon: Icons.fact_check_outlined,
                          onPressed: () => context.push('/student/status'),
                        ),
                        const SizedBox(height: 16),
                        PrimaryButton(
                          label: 'Staff Login',
                          icon: Icons.badge_outlined,
                          onPressed: () => context.push('/auth/login'),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Staff, Registrar, and Admin use Staff Login.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (setupMessage != null) ...[
                    const SizedBox(height: 16),
                    SectionCard(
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
