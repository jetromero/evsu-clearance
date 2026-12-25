import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:evsu_clearance/core/widgets/responsive_layout.dart';
import 'package:evsu_clearance/core/widgets/app_select_field.dart';
import 'package:evsu_clearance/core/widgets/design_widgets.dart';

void main() {
  testWidgets('Flexible tables and grids fit every width from 360 to 1920', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final width in [
      360,
      390,
      480,
      599,
      600,
      768,
      839,
      840,
      900,
      1024,
      1200,
      1440,
      1600,
      1920,
    ]) {
      tester.view.physicalSize = Size(width.toDouble(), 900);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdaptiveShell(
              child: SingleChildScrollView(
                child: ResponsiveGrid(
                  children: [
                    AppDataTable(
                      headers: const ['Name', 'Reference', 'Status'],
                      rows: const [
                        [
                          'A very long student name',
                          'EVSU-ABCD-EFGH-JKLM',
                          'Awaiting final confirmation',
                        ],
                      ],
                      onTap: (_) {},
                    ),
                    const Text('Second panel'),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'width $width');
      final horizontal = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.right,
      );
      expect(horizontal, findsNothing);
    }
  });
  testWidgets('Desktop select uses anchored popover and Escape cancels', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              child: AppSelectField<String>(
                label: 'Office',
                options: const [
                  AppSelectOption(value: 'a', label: 'Accountant'),
                  AppSelectOption(value: 'b', label: 'Librarian'),
                ],
                onChanged: (v) => picked = v,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Choose an option'));
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<String>), findsNWidgets(2));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(picked, isNull);
  });
  testWidgets('Expanded modal uses shared dialog instead of bottom sheet', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => showAppBottomSheet<void>(
                context: c,
                builder: (_) => const Text('Attachment preview'),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(AppDialogOrPanel), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
  });
}
