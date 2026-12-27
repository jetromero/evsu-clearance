import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:evsu_clearance/core/widgets/responsive_layout.dart';
import 'package:evsu_clearance/core/widgets/app_select_field.dart';
import 'package:evsu_clearance/core/widgets/design_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:evsu_clearance/core/theme/app_theme.dart';

void main() {
  testWidgets(
    'Shell rail keeps themed text and fixed icon centers during toggles',
    (tester) async {
      SharedPreferences.setMockInitialValues({'desktop_rail_collapsed': false});
      await RailPreferences.load();
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      // Match the shell: the rail is above and outside the page Scaffold.
      await tester.pumpWidget(
        MaterialApp(
          home: Row(
            children: [
              SideNavRail(
                items: const [
                  NavigationDestination(
                    icon: Icon(Icons.fact_check),
                    label: 'Verify',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.analytics),
                    label: 'Analytics',
                  ),
                ],
                counts: const [13, 0],
                selected: 1,
                onSelected: (_) {},
              ),
              const Expanded(child: Scaffold()),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final brand = tester.widget<Text>(find.text('EVSU Clearance'));
      expect(brand.style!.fontSize, 15);
      expect(brand.style!.fontWeight, FontWeight.w500);
      expect(brand.style!.color, AppTheme.text);
      expect(brand.style!.decoration, TextDecoration.none);
      expect(brand.maxLines, 2);
      expect(brand.textAlign, TextAlign.center);
      final inherited = DefaultTextStyle.of(
        tester.element(find.text('EVSU Clearance')),
      ).style;
      expect(inherited.decoration, isNot(TextDecoration.underline));
      final x = tester.getCenter(find.byIcon(Icons.fact_check)).dx;
      expect(tester.getCenter(find.byIcon(Icons.analytics)).dx, x);
      final stack = find
          .ancestor(
            of: find.byIcon(Icons.fact_check),
            matching: find.byType(Stack),
          )
          .first;
      expect(tester.getSize(stack), const Size(48, 48));
      expect(
        find.descendant(of: stack, matching: find.byType(Positioned)),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Collapse navigation'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getCenter(find.byIcon(Icons.fact_check)).dx, x);
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(find.text('EVSU Clearance'), findsNothing);
      expect(find.byTooltip('Verify'), findsOneWidget);
      tester
          .state<TooltipState>(find.byTooltip('Verify'))
          .ensureTooltipVisible();
      await tester.pumpAndSettle();
      expect(find.text('Verify'), findsOneWidget);
      Tooltip.dismissAllToolTips();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Expand navigation'));
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.byIcon(Icons.fact_check)).dx, x);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Rail defaults collapsed below 1100 and restores a saved expanded choice',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await RailPreferences.load();
      tester.view.physicalSize = const Size(1000, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Widget rail() => MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              SideNavRail(
                items: const [
                  NavigationDestination(
                    icon: Icon(Icons.settings),
                    label: 'Setup',
                  ),
                ],
                selected: 0,
                counts: const [3],
                onSelected: (_) {},
              ),
              const Expanded(child: SizedBox()),
            ],
          ),
        ),
      );
      await tester.pumpWidget(rail());
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(SideNavRail)).width, 72);
      expect(find.byTooltip('Setup'), findsOneWidget);
      expect(find.byType(BadgeMaroon), findsNothing);
      await tester.tap(find.byTooltip('Expand navigation'));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(SideNavRail)).width, 240);
      expect(find.widgetWithText(BadgeMaroon, '3'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(rail());
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(SideNavRail)).width, 240);
      expect(tester.takeException(), isNull);
    },
  );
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
