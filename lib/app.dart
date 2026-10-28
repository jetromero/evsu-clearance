import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'core/presentation/home_screen.dart';
import 'core/theme/app_theme.dart';

class ClearanceApp extends StatefulWidget {
  const ClearanceApp({super.key, this.setupMessage});

  final String? setupMessage;

  @override
  State<ClearanceApp> createState() => _ClearanceAppState();
}

class _ClearanceAppState extends State<ClearanceApp> {
  late final GoRouter _router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) =>
            HomeScreen(setupMessage: widget.setupMessage),
      ),
    ],
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'EVSU Ormoc Student Clearance',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light,
    routerConfig: _router,
  );
}
