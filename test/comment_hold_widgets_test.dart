import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:evsu_clearance/core/widgets/hold_banner.dart';
import 'package:evsu_clearance/core/widgets/comment_row.dart';

void main() {
  testWidgets('Holds show overdue/proof requirements and resolution note', (
    tester,
  ) async {
    Future<void> show(Map<String, dynamic> data) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HoldBanner(data: data, body: 'Pay at cashier'),
        ),
      ),
    );
    await show({
      'type_name': 'Unpaid balance',
      'days_left': -2,
      'requires_proof': true,
    });
    expect(find.text('2 days overdue'), findsOneWidget);
    expect(find.text('Proof required'), findsOneWidget);
    await show({
      'type_name': 'Unpaid balance',
      'resolved_at': '2026-12-24T00:00:00Z',
      'resolution_note': 'Receipt verified',
    });
    expect(find.text('Needs action'), findsNothing);
    expect(find.text('Receipt verified'), findsOneWidget);
  });
  testWidgets('Comment content wraps on a narrow screen', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: CommentRow(
              data: {
                'body':
                    'Please submit your supporting documents to this office.',
                'created_at': '2026-12-24T00:00:00Z',
              },
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('Please submit'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
