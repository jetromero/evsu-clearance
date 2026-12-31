import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:evsu_clearance/requests/presentation/verify_qr_screen.dart';
import 'package:evsu_clearance/requests/presentation/completed_claim_section.dart';
import 'package:evsu_clearance/core/widgets/file_upload_tile.dart';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:evsu_clearance/requests/presentation/release_section.dart';
import 'support/fake_repositories.dart';

void main() {
  for (final width in [390.0, 1440.0]) {
    for (final role in [StaffRole.admin, StaffRole.registrar]) {
      testWidgets('$role Release permission at width $width', (tester) async {
        tester.view.physicalSize = Size(width, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final auth = FakeAuthRepository(
          profile: testProfile(role: role),
          signedIn: true,
        );
        addTearDown(auth.events.close);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(auth),
              releaseRecordProvider('r').overrideWith((ref) async => false),
            ],
            child: const MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: QrVerifyResult(
                    data: {
                      'valid': true, 'released': false,
                      // Even an old server reply must not reveal Admin's Release button.
                      'can_release': true,
                      'request_id': 'r',
                      'student_name': 'Test student',
                      'reference_code': 'EVSU-ABCD-EFGH-JKLM',
                      'status': 'completed',
                      'approvers': [], 'completed_comments': [],
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Valid clearance'), findsOneWidget);
        expect(find.text('Student: Test student'), findsOneWidget);
        expect(
          find.text('Release'),
          role == StaffRole.admin ? findsNothing : findsOneWidget,
        );
      });
    }
  }
  Widget app(Widget child) => ProviderScope(
    child: MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
  testWidgets('Released QR shows claim instructions without a Release action', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        const QrVerifyResult(
          data: {
            'valid': true,
            'released': true,
            'can_release': false,
            'student_name': 'Test student',
            'reference_code': 'EVSU-ABCD-EFGH-JKLM',
            'status': 'released',
            'approvers': [],
            'completed_comments': [
              {
                'comment': 'My representative will claim.',
                'attachment_id': 'file',
                'attachment_available': false,
              },
            ],
          },
        ),
      ),
    );
    expect(find.text('Already released'), findsOneWidget);
    expect(find.text('My representative will claim.'), findsOneWidget);
    expect(find.text('Attachment expired or unavailable'), findsOneWidget);
    expect(find.text('Release'), findsNothing);
  });
  testWidgets('Claim form closes when server disallows adding comments', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        const CompletedClaimSection(
          reference: 'ref',
          canAdd: false,
          comments: [],
        ),
      ),
    );
    expect(find.byType(FileUploadTile), findsNothing);
    expect(find.text('Save claim instructions'), findsNothing);
  });
  testWidgets('Claim instructions reject empty comments', (tester) async {
    await tester.pumpWidget(
      app(
        const CompletedClaimSection(
          reference: 'ref',
          canAdd: true,
          comments: [],
        ),
      ),
    );
    await tester.ensureVisible(find.text('Save claim instructions'));
    await tester.tap(find.text('Save claim instructions'));
    await tester.pump();
    expect(find.text('Enter your claim instructions.'), findsOneWidget);
    expect(find.byType(FileUploadTile), findsOneWidget);
  });
}
