import 'dart:async';

import 'package:evsu_clearance/app.dart';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/fake_repositories.dart';

class SlowLogoutRepository extends FakeAuthRepository {
  SlowLogoutRepository() : super(profile: testProfile(), signedIn: true);
  final release = Completer<void>();
  int logouts = 0;
  @override
  Future<void> signOut() async {
    logouts++;
    await release.future;
    await super.signOut();
  }
}

Future<void> open(WidgetTester tester, FakeAuthRepository auth) async {
  addTearDown(auth.events.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [authRepositoryProvider.overrideWithValue(auth)],
      child: const ClearanceApp(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Login back works when pushed and when opened without history', (
    tester,
  ) async {
    await open(tester, FakeAuthRepository());
    await tap(tester, find.text('Log in'));
    await tap(tester, find.byTooltip('Back'));
    expect(find.text('Need a clearance?'), findsOneWidget);
    final router = GoRouter.of(tester.element(find.byType(Scaffold)));
    router.go('/auth/login');
    await tester.pumpAndSettle();
    expect(find.byTooltip('Back'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Need a clearance?'), findsOneWidget);
  });

  testWidgets(
    'Unsaved login input requires discard confirmation on Android back',
    (tester) async {
      await open(tester, FakeAuthRepository());
      await tap(tester, find.text('Log in'));
      await tester.enterText(
        find.byType(TextFormField).first,
        'staff@example.invalid',
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      expect(find.text('staff@example.invalid'), findsOneWidget);
      await tap(tester, find.byTooltip('Back'));
      await tap(tester, find.widgetWithText(FilledButton, 'Discard'));
      expect(find.text('Need a clearance?'), findsOneWidget);
    },
  );

  testWidgets(
    'Logout can be cancelled, blocks while pending, and returns Home',
    (tester) async {
      final auth = SlowLogoutRepository();
      await open(tester, auth);
      await tap(tester, find.byTooltip('Account'));
      await tap(tester, find.widgetWithText(ListTile, 'Log out'));
      expect(find.text('Are you sure you want to log out?'), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      expect(auth.logouts, 0);
      await tap(tester, find.byTooltip('Account'));
      await tap(tester, find.widgetWithText(ListTile, 'Log out'));
      await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Signing out...'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Signing out...'), findsOneWidget);
      expect(auth.logouts, 1);
      auth.release.complete();
      await tester.pumpAndSettle();
      expect(auth.userId, isNull);
      expect(find.text('Need a clearance?'), findsOneWidget);
      await tap(tester, find.text('Log in'));
      await tap(tester, find.byTooltip('Back'));
      expect(find.text('Need a clearance?'), findsOneWidget);
    },
  );

  testWidgets('Successful sign-in stays loading until the profile arrives', (
    tester,
  ) async {
    final auth = FakeAuthRepository(profile: testProfile())
      ..pendingProfile = Completer<StaffProfile?>();
    await open(tester, auth);
    await tap(tester, find.text('Log in'));
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'staff@example.invalid',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'ExamplePassword123!',
    );
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Welcome back'), findsNothing);
    expect(find.text('Loading your account...'), findsOneWidget);
    auth.pendingProfile!.complete(testProfile());
    await tester.pumpAndSettle();
    expect(find.text('Pending requests'), findsOneWidget);
  });
}
