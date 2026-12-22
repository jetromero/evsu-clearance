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
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppTheme.studentContentMaxWidth,
          ),
          child: Padding(
            padding: AppTheme.screenPadding,
            child: Column(
              children: [
                // Keep staff access visible while student content can scroll.
                Expanded(
                  child: SingleChildScrollView(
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
                              Text(
                                'Need a clearance?',
                                style: AppTheme.calloutTitle,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'No account needed. Enter your details and get a reference code.',
                                style: AppTheme.calloutBody,
                              ),
                              const SizedBox(height: 24),
                              SecondaryButton(
                                label: 'Request clearance',
                                icon: Icons.school_outlined,
                                onPressed: () =>
                                    context.push('/student/request'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        SecondaryButton(
                          label: 'Check status',
                          icon: Icons.fact_check_outlined,
                          onPressed: () => context.push('/student/status'),
                        ),
                        if (setupMessage != null) ...[
                          const SizedBox(height: 16),
                          AppCard(
                            child: Text(
                              setupMessage!,
                              style: AppTheme.requestProgram,
                            ),
                          ),
                        ],
                        const SizedBox(height: 32),
                      ],
                    ),
                  ),
                ),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Staff, Registrar, or Admin?',
                      style: AppTheme.requestProgram,
                    ),
                    AppTextButton(
                      isLink: true,
                      onPressed: () => context.push('/auth/login'),
                      child: const Text('Log in'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
