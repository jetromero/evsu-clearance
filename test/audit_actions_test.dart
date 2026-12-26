import 'package:evsu_clearance/core/data/approval_repository.dart';
import 'package:evsu_clearance/core/theme/app_theme.dart';
import 'package:evsu_clearance/core/utils/app_error.dart';
import 'package:evsu_clearance/core/widgets/app_confirm_dialog.dart';
import 'package:evsu_clearance/core/widgets/approval_pin_sheet.dart';
import 'package:evsu_clearance/core/widgets/design_widgets.dart';
import 'package:evsu_clearance/core/widgets/otp_field.dart';
import 'package:evsu_clearance/requests/presentation/verify_qr_screen.dart';
import 'package:evsu_clearance/requests/presentation/void_request_form.dart';
import 'package:evsu_clearance/requests/data/request_list_repository.dart';
import 'package:evsu_clearance/student/domain/student_clearance.dart';
import 'package:evsu_clearance/student/presentation/request_timeline.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Approvals implements ApprovalRepository {
  bool required = true, failPolicy = false, loseResponse = false;
  int sends = 0, attempts = 0, saved = 0;
  String? sentAction;
  @override
  Future<bool> pinRequired(String request, String action) async {
    if (failPolicy) throw const AppException('Refresh the request.');
    return required;
  }

  @override
  Future<void> sendPin(String request, String action) async {
    expect(request, 'synthetic-request');
    sends++;
    sentAction = action;
  }

  @override
  Future<Map<String, dynamic>> act(
    String rpc,
    Map<String, dynamic> params,
  ) async {
    attempts++;
    expect(params['p_request_id'], 'synthetic-request');
    if (required && params['p_pin'] != '123456') {
      return {'error': 'Invalid or expired PIN.'};
    }
    saved++;
    if (loseResponse) throw const AppException('Refresh the request.');
    return {'status': 'saved'};
  }
}

class _Action extends ConsumerStatefulWidget {
  const _Action(this.action);
  final String action;
  @override
  ConsumerState<_Action> createState() => _ActionState();
}

class _ActionState extends ConsumerState<_Action> {
  String outcome = 'Waiting';
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        Text(outcome),
        TextButton(
          onPressed: () async {
            if (!await showAppConfirmDialog(
              context,
              title: 'Confirm action?',
              message: 'Continue with this request?',
              confirmLabel: 'Continue',
            )) {
              return;
            }
            if (!context.mounted) return;
            try {
              final result = await showApprovalPinSheet(
                context,
                ref,
                requestId: 'synthetic-request',
                action: widget.action,
                rpc: 'tested_action',
                params: {'p_request_id': 'synthetic-request'},
              );
              if (mounted) {
                setState(
                  () => outcome = result == null ? 'Cancelled' : 'Saved',
                );
              }
            } catch (error) {
              if (mounted) setState(() => outcome = userMessage(error));
            }
          },
          child: const Text('Start'),
        ),
      ],
    ),
  );
}

void main() {
  testWidgets(
    'Completed without eligible QR retains its reference and release date',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: RequestTimeline(
                request: StudentRequest({
                  'request_id': 'request',
                  'reference_code': 'EVSU-ABCD-EFGH-JKLM',
                  'status': 'completed',
                  'program': 'Audit Program',
                  'academic_term': 'Audit Term',
                  'released': true,
                  'released_at': '2026-12-26T08:00:00Z',
                  'qr_eligible': false,
                  'steps': <Map<String, dynamic>>[],
                  'history': <Map<String, dynamic>>[],
                }),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(QrImageView), findsNothing);
      expect(find.text('EVSU-ABCD-EFGH-JKLM'), findsOneWidget);
      expect(find.byTooltip('Copy reference code'), findsOneWidget);
      expect(find.text('Released'), findsOneWidget);
      expect(find.text('Released: Dec 26, 2026'), findsOneWidget);
    },
  );
  test(
    'Archive distinguishes released records and preserves later void status',
    () {
      final data = <String, dynamic>{
        'status': 'completed',
        'releases': {'released_at': '2026-12-26'},
      };
      expect(RequestListRow(data).displayStatus, 'released');
      expect(RequestListRow(data).status, 'Released');
      expect(
        RequestListRow({...data, 'status': 'voided'}).displayStatus,
        'voided',
      );
      expect(
        RequestListRow({...data, 'releases': null}).displayStatus,
        'completed',
      );
    },
  );
  Future<void> start(
    WidgetTester tester,
    _Approvals repo,
    String action,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [approvalRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(theme: AppTheme.light, home: _Action(action)),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(repo.attempts, 0);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
  }

  for (final action in ['verify', 'approve', 'confirm', 'release']) {
    testWidgets(
      '$action confirms, sends PIN, rejects wrong code and submits correct code',
      (tester) async {
        final repo = _Approvals();
        await start(tester, repo, action);
        expect(repo.sends, 1);
        expect(repo.sentAction, action);
        expect(repo.saved, 0);
        expect(find.byType(OtpField), findsOneWidget);
        await tester.enterText(find.byType(TextField).first, '000000');
        await tester.pumpAndSettle();
        expect(repo.saved, 0);
        expect(find.text('Invalid or expired PIN.'), findsOneWidget);
        await tester.enterText(find.byType(TextField).first, '123456');
        await tester.pumpAndSettle();
        expect(repo.saved, 1);
        expect(find.text('Saved'), findsOneWidget);
        expect(find.byType(OtpField), findsNothing);
      },
    );
  }
  testWidgets('Cancelling a PIN makes no decision', (tester) async {
    final repo = _Approvals();
    await start(tester, repo, 'verify');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repo.attempts, 0);
    expect(find.text('Cancelled'), findsOneWidget);
  });
  testWidgets(
    'Server PIN exemption works without email; failed policy check fails closed',
    (tester) async {
      final repo = _Approvals()..required = false;
      await start(tester, repo, 'verify');
      expect(repo.saved, 1);
      expect(repo.sends, 0);
      await tester.pumpWidget(const SizedBox.shrink());
      final unavailable = _Approvals()..failPolicy = true;
      await start(tester, unavailable, 'verify');
      expect(unavailable.saved, 0);
      expect(unavailable.sends, 0);
      expect(find.text('Refresh the request.'), findsOneWidget);
    },
  );
  testWidgets(
    'Lost approval response leaves PIN dialog and asks owner screen to refresh',
    (tester) async {
      final repo = _Approvals()..loseResponse = true;
      await start(tester, repo, 'approve');
      await tester.enterText(find.byType(TextField).first, '123456');
      await tester.pumpAndSettle();
      expect(repo.saved, 1);
      expect(find.byType(OtpField), findsNothing);
      expect(find.text('Refresh the request.'), findsOneWidget);
    },
  );

  testWidgets(
    'Void requires a reason and confirmation, preserving the server timestamp',
    (tester) async {
      Map<String, dynamic>? saved;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            voidRequestProvider.overrideWithValue((params) async {
              saved = params;
            }),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  child: const Text('Open'),
                  onPressed: () => showAppBottomSheet<bool>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => const VoidRequestForm(
                      data: {
                        'id': 'request',
                        'reference_code': 'EVSU-ABCD-EFGH-JKLM',
                        'status': 'submitted',
                        'updated_at': '2026-12-26T00:00:00Z',
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Void request'));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a reason for voiding this request.'),
        findsOneWidget,
      );
      expect(saved, isNull);
      await tester.enterText(find.byType(TextFormField), 'Synthetic duplicate');
      await tester.tap(find.widgetWithText(FilledButton, 'Void request'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: find.byType(Dialog), matching: find.text('Cancel')),
      );
      await tester.pumpAndSettle();
      expect(saved, isNull);
      expect(find.text('Synthetic duplicate'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Void request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Void'));
      await tester.pumpAndSettle();
      expect(saved?['p_reason'], 'Synthetic duplicate');
      expect(saved?['p_expected_updated_at'], '2026-12-26T00:00:00Z');
      expect(find.byType(VoidRequestForm), findsNothing);
    },
  );
  testWidgets('A voided previously released QR is shown as not valid', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: QrVerifyResult(
              data: {'valid': false, 'released': true, 'can_release': false},
            ),
          ),
        ),
      ),
    );
    expect(find.text('Not valid'), findsOneWidget);
    expect(find.text('Already released'), findsNothing);
  });
  test(
    'Workflow errors explain blocked actions without revealing raw database errors',
    () {
      expect(
        userMessage(
          const PostgrestException(message: 'Resolve every open hold first.'),
        ),
        'Resolve every open hold first.',
      );
      expect(
        userMessage(
          const PostgrestException(
            message: 'private table credentials student secret',
          ),
        ),
        isNot(contains('private table')),
      );
    },
  );
}
