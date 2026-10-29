import 'package:evsu_clearance/app.dart';
import 'package:evsu_clearance/core/theme/app_theme.dart';
import 'package:evsu_clearance/core/widgets/status_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets(
    'Home fits a small phone with large text and responds to both buttons',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(
        const ProviderScope(
          // Test errors immediately; production keeps Riverpod's retry policy.
          retry: _noRetry,
          child: ClearanceApp(
            setupMessage:
                'Preview mode: Supabase configuration is not supplied.',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('EVSU Ormoc Student Clearance'), findsOneWidget);
      expect(find.byType(Image), findsNWidgets(2));

      for (final label in ["I'm a Student"]) {
        final button = find.widgetWithText(FilledButton, label);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(find.text('Request clearance'), findsOneWidget);
        expect(
          find.text(
            'Student services are unavailable until Supabase is configured.',
          ),
          findsOneWidget,
        );
        GoRouter.of(tester.element(find.byType(Scaffold))).pop();
        await tester.pumpAndSettle();
      }
      final staffLogin = find.widgetWithText(OutlinedButton, 'Staff Login');
      await tester.ensureVisible(staffLogin);
      await tester.tap(staffLogin);
      await tester.pumpAndSettle();
      expect(find.text('Welcome back'), findsOneWidget);
      expect(
        find.text('Sign-in is unavailable until Supabase is configured.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Sign in'))
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Every status has both a distinct label and icon', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Column(
            children: [
              for (final status in ClearanceStatus.values)
                StatusChip(status: status),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final label in [
      'Approved',
      'Pending',
      'Rejected',
      'Not yet reached',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    for (final icon in [
      Icons.check_circle_outline,
      Icons.schedule,
      Icons.cancel_outlined,
      Icons.remove_circle_outline,
    ]) {
      expect(find.byIcon(icon), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });
}

Duration? _noRetry(int retryCount, Object error) => null;
