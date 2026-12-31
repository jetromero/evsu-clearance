import 'dart:async';
import 'dart:convert';

import 'package:evsu_clearance/admin/data/admin_repository.dart';
import 'package:evsu_clearance/app.dart';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/data/recovery_link_source.dart';
import 'package:evsu_clearance/auth/domain/recovery_links.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/fake_repositories.dart';

class FakeLinks implements RecoveryLinkSource {
  FakeLinks({this.initial});
  final Uri? initial;
  final events = StreamController<Uri>.broadcast();
  @override
  Stream<Uri> get links => events.stream;
  @override
  Future<Uri?> initialLink() async => initial;
}

Future<void> open(
  WidgetTester tester,
  FakeAuthRepository auth,
  FakeLinks links, {
  FakeAdminRepository? admin,
}) async {
  addTearDown(auth.events.close);
  addTearDown(links.events.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        recoveryLinkSourceProvider.overrideWithValue(links),
        if (admin != null) adminRepositoryProvider.overrideWithValue(admin),
      ],
      child: const ClearanceApp(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
  final confirmLabel = switch (text) {
    'Send reset email' => 'Send email',
    'Save new password' => 'Reset password',
    _ => null,
  };
  if (confirmLabel != null && find.byType(Dialog).evaluate().isNotEmpty) {
    await tester.tap(find.widgetWithText(FilledButton, confirmLabel));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('Backup code works without requesting email from this browser', (
    tester,
  ) async {
    final auth = FakeAuthRepository(profile: testProfile());
    await open(tester, auth, FakeLinks());
    await tapText(tester, 'Log in');
    await tapText(tester, 'Forgot password?');
    await tester.enterText(find.byType(TextFormField), 'staff@example.invalid');
    await tapText(tester, 'I have an email code');
    final firstDigit = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.semanticCounterText == 'Code digit 1',
    );
    await tester.ensureVisible(firstDigit);
    await tester.enterText(firstDigit, '012345');
    await tester.pumpAndSettle();
    expect(auth.resetEmails, 0);
    expect(find.text('Set new password'), findsOneWidget);
    expect(find.textContaining('same browser'), findsNothing);
  });

  final callback = Uri.parse(
    '$passwordResetRedirect?token_hash=fixture-token-hash-for-test&type=recovery',
  );

  test(
    'Browser invites at Site URL route to setup; plain refresh has no callback',
    () {
      final base = Uri.parse('https://clearance.example.edu/');
      final invite = Uri.parse(
        '$base#type=invite&access_token=fixture&refresh_token=fixture',
      );
      expect(isBrowserPasswordResetLink(invite, base), isTrue);
      expect(hasAuthCallback(invite), isTrue);
      expect(
        isBrowserPasswordResetLink(
          Uri.parse('$base#error=access_denied&error_code=otp_expired'),
          base,
        ),
        isTrue,
      );
      expect(
        isBrowserPasswordResetLink(
          Uri.parse('$base#type=signup&access_token=fixture'),
          base,
        ),
        isFalse,
      );
      expect(
        isBrowserPasswordResetLink(invite, Uri.parse('https://evil.invalid')),
        isFalse,
      );
      expect(hasAuthCallback(Uri.parse('${base}auth/reset-password')), isFalse);
      expect(
        hasAuthCallback(Uri.parse('${base}auth/reset-password?error=expired')),
        isTrue,
      );
      expect(hasAuthCallback(callback), isTrue);
    },
  );

  test(
    'Only the exact callback is accepted; URI type alone is not recovery proof',
    () {
      expect(isPasswordResetLink(callback), isTrue);
      for (final uri in [
        'https://auth/reset-password',
        'ph.edu.evsu.clearance://evil/reset-password',
        'ph.edu.evsu.clearance://auth/other',
        'ph.edu.evsu.clearance://user@auth/reset-password',
      ]) {
        expect(isPasswordResetLink(Uri.parse(uri)), isFalse);
      }
      String token(Object amr) =>
          'header.${base64Url.encode(utf8.encode(jsonEncode({'amr': amr})))}.signature';
      expect(
        isRecoveryAccessToken(
          token([
            {'method': 'recovery'},
          ]),
        ),
        isTrue,
      );
      expect(isRecoveryAccessToken(token(['invite'])), isTrue);
      expect(
        isRecoveryAccessToken(
          token([
            {'method': 'password'},
          ]),
        ),
        isFalse,
      );
      expect(isRecoveryAccessToken('type=recovery'), isFalse);
      expect(isRecoveryAccessToken('bad.token.value'), isFalse);
    },
  );

  testWidgets('Forgot link validates email and displays a neutral response', (
    tester,
  ) async {
    final auth = FakeAuthRepository(profile: testProfile());
    await open(tester, auth, FakeLinks());
    await tapText(tester, 'Log in');
    await tapText(tester, 'Forgot password?');
    await tapText(tester, 'Send reset email');
    expect(auth.resetEmails, 0);
    expect(find.text('Enter your email address.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'staff@example.invalid');
    await tapText(tester, 'Send reset email');
    expect(auth.resetEmails, 1);
    expect(find.textContaining('If an account exists'), findsOneWidget);
    expect(find.textContaining('Resend in'), findsOneWidget);
    await tapText(tester, 'Back to staff login');
  });

  testWidgets(
    'Cold-start reset link is consumed once and forces password setup',
    (tester) async {
      final auth = FakeAuthRepository(profile: testProfile(mustChange: true));
      final links = FakeLinks(initial: callback);
      await open(tester, auth, links);
      expect(find.text('Set new password'), findsOneWidget);
      expect(find.text('Current / temporary password'), findsNothing);
      links.events.add(callback);
      await tester.pumpAndSettle();
      expect(auth.openedLinks, 1);
      GoRouter.of(tester.element(find.byType(Scaffold))).go('/staff');
      await tester.pumpAndSettle();
      expect(find.text('Set new password'), findsOneWidget);
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'MyNewPassword123!',
      );
      await tester.enterText(find.byType(TextFormField).at(1), 'Mismatch123!');
      await tapText(tester, 'Save new password');
      expect(auth.passwordChanges, 0);
      expect(find.text('Passwords must match.'), findsOneWidget);
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'MyNewPassword123!',
      );
      await tapText(tester, 'Save new password');
      expect(auth.passwordChanges, 1);
      expect(auth.userId, isNull);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(
        find.text('Password changed. Sign in with your new password.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Warm reset link takes a signed-in Admin away from role screens',
    (tester) async {
      final auth = FakeAuthRepository(
        profile: testProfile(role: StaffRole.admin),
        signedIn: true,
      );
      final links = FakeLinks();
      await open(tester, auth, links, admin: FakeAdminRepository());
      expect(find.text('Staff accounts'), findsOneWidget);
      links.events.add(
        Uri.parse('ph.edu.evsu.clearance://other/reset-password'),
      );
      await tester.pumpAndSettle();
      expect(auth.openedLinks, 0);
      links.events.add(callback);
      await tester.pumpAndSettle();
      expect(find.text('Set new password'), findsOneWidget);
      GoRouter.of(tester.element(find.byType(Scaffold))).go('/admin/create');
      await tester.pumpAndSettle();
      expect(find.text('Set new password'), findsOneWidget);
    },
  );

  testWidgets(
    'Restored recovery session cannot bypass reset after app restart',
    (tester) async {
      final auth = FakeAuthRepository(
        profile: testProfile(role: StaffRole.registrar),
        signedIn: true,
      )..isRecoverySession = true;
      auth.failRecoveryLink =
          true; // A plain page refresh must not exchange a link.
      await open(
        tester,
        auth,
        FakeLinks(initial: Uri.parse(passwordResetRedirect)),
      );
      expect(find.text('Set new password'), findsOneWidget);
      expect(find.text('Verify requests'), findsNothing);
    },
  );

  testWidgets(
    'Expired link clears old access and lets the user request another',
    (tester) async {
      final auth = FakeAuthRepository(profile: testProfile(), signedIn: true)
        ..failRecoveryLink = true;
      await open(tester, auth, FakeLinks(initial: callback));
      expect(find.text('Reset link unavailable'), findsOneWidget);
      expect(
        find.textContaining('This link has expired. Request a new one.'),
        findsOneWidget,
      );
      expect(auth.userId, isNull);
      await tapText(tester, 'Request a new email');
      expect(find.text('Reset your password'), findsOneWidget);
    },
  );

  testWidgets(
    'Failed recovery update retains setup screen and does not sign out',
    (tester) async {
      final auth = FakeAuthRepository(profile: testProfile(mustChange: true))
        ..failPassword = true;
      await open(tester, auth, FakeLinks(initial: callback));
      for (final field in find.byType(TextFormField).evaluate().toList()) {
        await tester.enterText(
          find.byWidget(field.widget),
          'MyNewPassword123!',
        );
      }
      await tapText(tester, 'Save new password');
      expect(find.text('Password could not be changed.'), findsOneWidget);
      expect(auth.profile!.mustChangePassword, isTrue);
      expect(auth.userId, isNotNull);
    },
  );

  testWidgets('Admin can send a reset email without toggling account status', (
    tester,
  ) async {
    final admin = FakeAdminRepository();
    await open(
      tester,
      FakeAuthRepository(
        profile: testProfile(role: StaffRole.admin),
        signedIn: true,
      ),
      FakeLinks(),
      admin: admin,
    );
    await tapText(tester, 'Test Staff');
    await tapText(tester, 'Reset password / resend invite');
    await tapText(tester, 'Send email');
    expect(admin.resetEmails, 1);
    expect(admin.toggles, 0);
    expect(find.textContaining('Reset email requested.'), findsOneWidget);
  });

  testWidgets('Inactive staff reset action is disabled', (tester) async {
    final admin = FakeAdminRepository()..staff = [testProfile(active: false)];
    await open(
      tester,
      FakeAuthRepository(
        profile: testProfile(role: StaffRole.admin),
        signedIn: true,
      ),
      FakeLinks(),
      admin: admin,
    );
    await tapText(tester, 'Test Staff');
    final action = tester.widget<ListTile>(
      find.widgetWithText(ListTile, 'Reset password / resend invite'),
    );
    expect(action.enabled, isFalse);
    expect(action.onTap, isNull);
    expect(admin.resetEmails, 0);
  });
}
