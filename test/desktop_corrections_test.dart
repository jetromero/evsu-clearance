import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:evsu_clearance/core/widgets/responsive_layout.dart';

void main() {
  testWidgets(
    'Table empty message stays below headers and sort arrow follows its label',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppDataTable(
              headers: const ['Student', 'Reference'],
              rows: const [],
              onTap: (_) {},
            ),
          ),
        ),
      );
      expect(
        tester.getTopLeft(find.text('No matching requests')).dy,
        greaterThan(tester.getBottomLeft(find.text('Student')).dy),
      );
      await tester.tap(find.text('Student'));
      await tester.pump();
      expect(find.byIcon(Icons.arrow_upward), findsOneWidget);
      expect(
        tester.getTopLeft(find.byIcon(Icons.arrow_upward)).dx,
        closeTo(tester.getTopRight(find.text('Student')).dx, 1),
      );
      await tester.tap(find.text('Reference'));
      await tester.pump();
      expect(find.byIcon(Icons.arrow_upward), findsOneWidget);
      expect(
        tester.getTopLeft(find.byIcon(Icons.arrow_upward)).dx,
        closeTo(tester.getTopRight(find.text('Reference')).dx, 1),
      );
    },
  );

  testWidgets(
    'Request column widths preserve student space and hide optional columns',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const name =
          'A long student name that needs an ellipsis in a narrow list';
      for (final width in [580.0, 759.0, 810.0, 1000.0]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: width,
                child: AppDataTable(
                  headers: const [
                    'Student',
                    'Reference',
                    'Program',
                    'Type',
                    'Status',
                    'Submitted',
                  ],
                  rows: const [
                    [
                      name,
                      'EVSU-ABCD-EFGH-JKLM',
                      'BSIT',
                      'Graduating',
                      'To verify',
                      'Dec 27, 2026',
                    ],
                  ],
                  columnWidths: const {1: 170, 2: 90, 3: 110, 4: 120, 5: 120},
                  hideBelow: const {3: 810, 5: 810},
                  onTap: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Type'), width < 810 ? findsNothing : findsOneWidget);
        expect(
          find.text('Submitted'),
          width < 810 ? findsNothing : findsOneWidget,
        );
        expect(find.byTooltip(name), findsOneWidget);
        final row = find
            .ancestor(of: find.text(name), matching: find.byType(InkWell))
            .first;
        expect(tester.getSize(row).height, 56);
        final studentColumn = find
            .ancestor(of: find.text(name), matching: find.byType(Expanded))
            .first;
        expect(tester.getSize(studentColumn).width, greaterThanOrEqualTo(200));
        expect(tester.widget<Text>(find.text(name)).maxLines, 1);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Master detail reserves 520 for details and gives remaining width to list',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MasterDetailLayout(
              master: SizedBox(key: Key('master')),
              detail: SizedBox(key: Key('detail')),
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byKey(const Key('detail'))).width, 520);
      expect(tester.getSize(find.byKey(const Key('master'))).width, 1079);
    },
  );
}
