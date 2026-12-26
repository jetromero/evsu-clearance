import 'dart:async';
import 'package:evsu_clearance/core/theme/app_theme.dart';
import 'package:evsu_clearance/core/widgets/secondary_button.dart';
import 'package:evsu_clearance/student/data/student_repository.dart';
import 'package:evsu_clearance/student/presentation/email_verification.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'student_flow_test.dart' show FakeStudentRepository;

class _Repository extends FakeStudentRepository {
  final verified = Completer<String>();
  int checks = 0;
  @override
  Future<String> verifyOtp(
    String email,
    String id,
    String code, {
    String purpose = 'submit',
  }) {
    checks++;
    return verified.future;
  }
}

void main() {
  for (final dialog in [false, true]) {
    testWidgets(
      'Email code fills column and preserves automatic verification (dialog=$dialog)',
      (tester) async {
        tester.view.physicalSize = const Size(390, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final email = TextEditingController(text: 'student@example.invalid');
        addTearDown(email.dispose);
        final repository = _Repository();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              studentRepositoryProvider.overrideWithValue(repository),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: MediaQuery(
                  data: const MediaQueryData(
                    size: Size(390, 900),
                    textScaler: TextScaler.linear(1.3),
                  ),
                  child: dialog
                      ? const FindReferencesDialog()
                      : Padding(
                          padding: const EdgeInsets.all(16),
                          child: EmailVerification(
                            emailController: email,
                            onVerified: (_) {},
                          ),
                        ),
                ),
              ),
            ),
          ),
        );
        if (dialog) {
          await tester.enterText(
            find.byType(TextFormField),
            'student@example.invalid',
          );
        }
        await tester.tap(find.text('Send code'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Enter the 6-digit code we sent to student@example.invalid',
          ),
          findsOneWidget,
        );
        final boxes = find.descendant(
          of: find.byType(OtpField),
          matching: find.byType(TextField),
        );
        expect(boxes, findsNWidgets(6));
        final width = tester.getSize(find.byType(OtpField)).width;
        final boxWidth = (width - 40) / 6;
        for (var i = 0; i < 6; i++) {
          expect(tester.getSize(boxes.at(i)).width, closeTo(boxWidth, .01));
          expect(tester.getSize(boxes.at(i)).height, 52);
          final field = tester.widget<TextField>(boxes.at(i));
          expect(field.style?.height, 1);
          expect(field.decoration?.contentPadding, EdgeInsets.zero);
        }
        await tester.pump(const Duration(seconds: 6));
        expect(find.text('Resend code in 54s'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('Resend code in 54s')).dx,
          tester.getTopLeft(find.byType(OtpField)).dx,
        );
        await tester.enterText(boxes.first, '123456');
        await tester.pump();
        expect(repository.checks, 1);
        expect(
          tester
              .widget<SecondaryButton>(find.byType(SecondaryButton))
              .isLoading,
          true,
        );
        repository.verified.complete('verified-token');
        await tester.pumpAndSettle();
        expect(find.text('Email verified'), findsOneWidget);
        expect(find.byType(OtpField), findsNothing);
        await tester.tap(find.text('Change email'));
        await tester.pumpAndSettle();
        expect(find.text('Email verified'), findsNothing);
        expect(
          tester.widget<TextFormField>(find.byType(TextFormField)).enabled,
          true,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
