import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:evsu_clearance/core/widgets/approval_pin_sheet.dart';
import 'package:evsu_clearance/core/widgets/approver_line.dart';

void main() {
  testWidgets('Release send failure is explicit and cannot submit a PIN', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ApprovalPinSheet(
            requestId: 'r',
            action: 'release',
            send: (_, _) async => throw StateError('private provider failure'),
            act: (_) async {
              attempts++;
              return {};
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text("We couldn't send the PIN. Try again."), findsOneWidget);
    expect(find.text('We sent a 6-digit PIN to your email'), findsNothing);
    expect(find.textContaining('private provider'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).enabled,
      false,
    );
    expect(attempts, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'PIN sends on opening; paste submits; five wrong attempts lock input',
    (tester) async {
      int sends = 0, actions = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ApprovalPinSheet(
              requestId: 'r',
              action: 'approve',
              send: (_, _) async {
                sends++;
              },
              act: (pin) async {
                actions++;
                expect(pin, '123456');
                return {'error': 'Invalid or expired PIN.'};
              },
            ),
          ),
        ),
      );
      await tester.pump();
      expect(sends, 1);
      for (var i = 0; i < 5; i++) {
        await tester.enterText(find.byType(TextField).first, '123456');
        await tester.pump();
        await tester.pump();
      }
      expect(actions, 5);
      expect(
        find.text('Too many attempts. Request a new PIN.'),
        findsOneWidget,
      );
      expect(
        (tester.widget(find.byType(TextField).first) as TextField).enabled,
        false,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'Approver snapshots show name position date and acting-for label',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ApproverLine(
              data: {
                'approver_name': 'Alex',
                'approver_position': 'Librarian',
                'acted_at': '2026-12-25T00:00:00Z',
                'acted_for_name': 'Sam',
              },
            ),
          ),
        ),
      );
      expect(
        find.textContaining('Approved by Alex, Librarian'),
        findsOneWidget,
      );
      expect(find.text('Acting for Sam'), findsOneWidget);
    },
  );
}
