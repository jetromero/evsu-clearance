import 'package:evsu_clearance/core/presentation/home_screen.dart';
import 'package:evsu_clearance/core/theme/app_theme.dart';
import 'package:evsu_clearance/core/widgets/app_confirm_dialog.dart';
import 'package:evsu_clearance/core/widgets/design_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Home stays centered and bounded at tablet and desktop widths', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    for (final width in [360.0, 700.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light, home: const HomeScreen()),
      );
      final card = tester.getRect(find.byType(CalloutCard));
      expect(card.width, lessThanOrEqualTo(AppTheme.studentContentMaxWidth));
      expect(card.center.dx, closeTo(width / 2, 1));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Desktop modals are bounded and phone sheets stay sheets', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    for (final width in [360.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  TextButton(
                    onPressed: () => showAppBottomSheet<void>(
                      context: context,
                      builder: (_) => const SizedBox(
                        height: 160,
                        child: Text('Sheet content'),
                      ),
                    ),
                    child: const Text('Sheet'),
                  ),
                  TextButton(
                    onPressed: () => showAppConfirmDialog(
                      context,
                      title: 'Confirm',
                      message: 'Proceed?',
                      confirmLabel: 'Continue',
                    ),
                    child: const Text('Open confirm'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Sheet'));
      await tester.pumpAndSettle();
      expect(
        find.byType(BottomSheet),
        width < 840 ? findsOneWidget : findsNothing,
      );
      if (width >= 840) {
        final rect = tester.getRect(
          find
              .descendant(
                of: find.byType(Dialog),
                matching: find.byType(Material),
              )
              .first,
        );
        expect(rect.width, lessThanOrEqualTo(480));
        expect(rect.center.dx, closeTo(width / 2, 1));
      }
      Navigator.of(tester.element(find.text('Sheet content'))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open confirm'));
      await tester.pumpAndSettle();
      if (width >= 840) {
        expect(
          tester
              .getSize(
                find
                    .descendant(
                      of: find.byType(Dialog),
                      matching: find.byType(Material),
                    )
                    .first,
              )
              .width,
          lessThanOrEqualTo(480),
        );
      }
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }
  });
}
