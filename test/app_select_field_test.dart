import 'package:evsu_clearance/core/theme/app_theme.dart';
import 'package:evsu_clearance/core/widgets/app_select_field.dart';
import 'package:evsu_clearance/core/widgets/app_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _options = [
  AppSelectOption(value: 'financial', label: 'Financial Difficulties'),
  AppSelectOption(value: 'other', label: 'Other', requiresText: true),
];

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _open(
  WidgetTester tester,
  TextEditingController other,
  ValueChanged<String?> onChanged,
) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: Padding(
          padding: AppTheme.screenPadding,
          child: AppSelectField<String>(
            label: 'Reason',
            initialValue: 'financial',
            options: _options,
            otherController: other,
            onChanged: onChanged,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Sheet marks the saved choice and dismissal leaves it unchanged',
    (tester) async {
      final other = TextEditingController();
      addTearDown(other.dispose);
      final changes = <String?>[];
      await _open(tester, other, changes.add);
      await _tap(tester, find.byType(AppSelectField<String>));
      final selected = find.widgetWithText(ListTile, 'Financial Difficulties');
      expect(tester.widget<ListTile>(selected).selected, isTrue);
      expect(
        find.descendant(of: selected, matching: find.byIcon(Icons.check)),
        findsOneWidget,
      );
      expect(tester.getSize(selected).height, greaterThanOrEqualTo(48));
      await _tap(tester, find.text('Other').last);
      await tester.enterText(find.byType(TextFormField), 'An unsaved draft');
      await _tap(tester, find.byTooltip('Close'));
      expect(changes, isEmpty);
      expect(other.text, isEmpty);
      expect(find.text('Financial Difficulties'), findsOneWidget);
    },
  );

  testWidgets(
    'Other validates, saves after the callback, and preserves edits on cancel',
    (tester) async {
      final other = TextEditingController();
      addTearDown(other.dispose);
      final changes = <String?>[];
      await _open(tester, other, (value) {
        changes.add(value);
        other.clear(); // Same stale-text clearing as the student request form.
      });
      await _tap(tester, find.byType(AppSelectField<String>));
      await _tap(tester, find.text('Other').last);
      await _tap(tester, find.text('Done'));
      expect(find.text('Please explain your reason.'), findsOneWidget);
      expect(changes, isEmpty);
      await tester.enterText(
        find.byType(TextFormField),
        'Relocating next term',
      );
      await _tap(tester, find.text('Done'));
      expect(changes, ['other']);
      expect(other.text, 'Relocating next term');
      await _tap(tester, find.byType(AppSelectField<String>));
      expect(find.text('Relocating next term'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), 'Discard this edit');
      await _tap(tester, find.byTooltip('Close'));
      expect(other.text, 'Relocating next term');
      expect(changes, ['other']);
    },
  );

  testWidgets(
    'Other stays usable on a small phone with large text and a keyboard',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final other = TextEditingController();
      addTearDown(other.dispose);
      await _open(tester, other, (_) {});
      await _tap(tester, find.byType(AppSelectField<String>));
      await _tap(tester, find.text('Other').last);
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(AppTextField));
      await tester.enterText(
        find.byType(TextFormField),
        'Moving to another city',
      );
      expect(find.text('0/2000'), findsNothing);
      await _tap(tester, find.text('Done'));
      expect(other.text, 'Moving to another city');
      expect(tester.takeException(), isNull);
    },
  );
}
