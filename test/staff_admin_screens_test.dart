import 'package:evsu_clearance/admin/data/admin_repository.dart';
import 'package:evsu_clearance/app.dart';
import 'package:evsu_clearance/core/widgets/app_select_field.dart';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/fake_repositories.dart';

Future<void> openApp(
  WidgetTester tester,
  FakeAuthRepository auth, {
  FakeAdminRepository? admin,
}) async {
  addTearDown(auth.events.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        if (admin != null) adminRepositoryProvider.overrideWithValue(admin),
      ],
      child: const ClearanceApp(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> press(WidgetTester tester, String text) async {
  final button = find.ancestor(
    of: find.text(text),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is TextButton ||
          widget is FilledButton ||
          widget is OutlinedButton ||
          widget is FloatingActionButton ||
          widget is ListTile,
    ),
  );
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
  if (text == 'Set password' && find.byType(Dialog).evaluate().isNotEmpty) {
    await tester.tap(find.widgetWithText(FilledButton, 'Set password'));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets(
    'Admin email change requires confirmation and normalizes the address',
    (tester) async {
      final admin = FakeAdminRepository();
      await openApp(
        tester,
        FakeAuthRepository(
          profile: testProfile(role: StaffRole.admin, id: 'admin-id'),
          signedIn: true,
        ),
        admin: admin,
      );
      await tester.tap(find.text('Test Staff').first);
      await tester.pumpAndSettle();
      await press(tester, 'Change email');
      await tester.enterText(
        find.byType(TextFormField).last,
        ' New@Example.Invalid ',
      );
      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Change email'),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Change email'));
      await tester.pumpAndSettle();
      expect(admin.changedEmail, isNull);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel').last);
      await tester.pumpAndSettle();
      expect(admin.changedEmail, isNull);
      await tester.tap(find.widgetWithText(FilledButton, 'Change email'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Change email').last);
      await tester.pumpAndSettle();
      expect(admin.changedEmail, ['test-user', 'new@example.invalid']);
      expect(
        find.textContaining('Email changed. The staff member'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Admin hands over a department position only after confirmation',
    (tester) async {
      final admin = FakeAdminRepository();
      await openApp(
        tester,
        FakeAuthRepository(
          profile: testProfile(role: StaffRole.admin),
          signedIn: true,
        ),
        admin: admin,
      );
      final link = find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Setup'),
      );
      await tester.ensureVisible(link);
      await tester.pumpAndSettle();
      await tester.tap(link);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(ListTile, 'Positions and step order'),
      );
      await tester.pumpAndSettle();
      Future<void> choose(String label, String option) async {
        final field = find.byWidgetPredicate(
          (w) => w is AppSelectField && w.label == label,
        );
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        await tester.tap(field);
        await tester.pumpAndSettle();
        await tester.tap(find.text(option).last);
        await tester.pumpAndSettle();
      }

      await choose('Position', 'Department Head');
      expect(find.text('Department'), findsOneWidget);
      await choose('Department', 'Test Department');
      await choose(
        'New signatory',
        'Test Staff \u00b7 staff@example.invalid \u00b7 Accountant Designate',
      );
      await press(tester, 'Reassign position');
      expect(find.text('Reassign position?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(admin.reassignments, 0);
      await press(tester, 'Reassign position');
      await tester.tap(find.widgetWithText(FilledButton, 'Reassign'));
      await tester.pumpAndSettle();
      expect(admin.lastReassignment, ['head', 'test-user', 'department']);
      expect(admin.reassignments, 1);
      expect(find.textContaining('Position reassigned.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Invalid credentials show an error and do not open protected screens',
    (tester) async {
      final auth = FakeAuthRepository(profile: testProfile())..failLogin = true;
      await openApp(tester, auth);
      await press(tester, 'Log in');
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'staff@example.invalid',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'wrong-password',
      );
      await press(tester, 'Sign in');
      expect(find.text('Email or password is incorrect.'), findsOneWidget);
      expect(find.text('Pending requests'), findsNothing);
      expect(find.text('Sign up'), findsNothing);
    },
  );

  for (final role in StaffRole.values) {
    testWidgets(
      'Restored ${role.name} session opens its own home and guards other routes',
      (tester) async {
        await openApp(
          tester,
          FakeAuthRepository(profile: testProfile(role: role), signedIn: true),
          admin: FakeAdminRepository(),
        );
        final title = switch (role) {
          StaffRole.admin => 'Staff accounts',
          StaffRole.registrar => 'Verify',
          StaffRole.staff => 'Pending requests',
        };
        final heading = role == StaffRole.registrar
            ? find.widgetWithText(AppBar, title)
            : find.text(title);
        expect(heading, findsOneWidget);
        final router = GoRouter.of(tester.element(find.byType(Scaffold).first));
        router.go(role == StaffRole.admin ? '/staff' : '/admin/create');
        await tester.pumpAndSettle();
        expect(heading, findsOneWidget);
      },
    );
  }

  testWidgets(
    'First login cannot bypass password setup, then requires a fresh sign-in',
    (tester) async {
      final auth = FakeAuthRepository(
        profile: testProfile(mustChange: true),
        signedIn: true,
      );
      await openApp(tester, auth);
      expect(find.text('Set your password'), findsOneWidget);
      GoRouter.of(tester.element(find.byType(Scaffold))).go('/staff');
      await tester.pumpAndSettle();
      expect(find.text('Set your password'), findsOneWidget);
      await press(tester, 'Set password');
      expect(auth.passwordChanges, 0);
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'TemporaryPassword123!',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'MyNewPassword123!',
      );
      await tester.enterText(
        find.byType(TextFormField).at(2),
        'MyNewPassword123!',
      );
      await press(tester, 'Set password');
      expect(auth.passwordChanges, 1);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(
        find.text('Password changed. Sign in with your new password.'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'staff@example.invalid',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'MyNewPassword123!',
      );
      await press(tester, 'Sign in');
      expect(find.text('Pending requests'), findsOneWidget);
    },
  );

  testWidgets('Password service failure keeps first-login screen locked', (
    tester,
  ) async {
    final auth = FakeAuthRepository(
      profile: testProfile(mustChange: true),
      signedIn: true,
    )..failPassword = true;
    await openApp(tester, auth);
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'TemporaryPassword123!',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'MyNewPassword123!',
    );
    await tester.enterText(
      find.byType(TextFormField).at(2),
      'MyNewPassword123!',
    );
    await press(tester, 'Set password');
    expect(find.text('Password could not be changed.'), findsOneWidget);
    expect(find.text('Pending requests'), findsNothing);
  });

  testWidgets('Admin deactivates and reactivates a listed account', (
    tester,
  ) async {
    final admin = FakeAdminRepository();
    await openApp(
      tester,
      FakeAuthRepository(
        profile: testProfile(role: StaffRole.admin),
        signedIn: true,
      ),
      admin: admin,
    );
    await press(tester, 'Test Staff');
    await press(tester, 'Deactivate');
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.widgetWithText(FilledButton, 'Deactivate'),
      ),
    );
    await tester.pumpAndSettle();
    expect(admin.toggles, 1);
    expect(find.widgetWithText(ListTile, 'Inactive'), findsOneWidget);
    await press(tester, 'Test Staff');
    await press(tester, 'Reactivate');
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.widgetWithText(FilledButton, 'Reactivate'),
      ),
    );
    await tester.pumpAndSettle();
    expect(admin.toggles, 2);
    expect(find.text('Active'), findsOneWidget);
  });

  testWidgets(
    'Admin creation requires a department for Department Head and shows a one-time password',
    (tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final admin = FakeAdminRepository();
      await openApp(
        tester,
        FakeAuthRepository(
          profile: testProfile(role: StaffRole.admin),
          signedIn: true,
        ),
        admin: admin,
      );
      await press(tester, 'Create staff account');
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'New Department Head',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'new@example.invalid',
      );
      final position = find.byWidgetPredicate(
        (widget) =>
            widget is AppSelectField<String> && widget.label == 'Position',
      );
      await tester.ensureVisible(position);
      await tester.tap(position);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Department Head').last);
      await tester.pumpAndSettle();
      await press(tester, 'Create account');
      expect(admin.creations, 0);
      expect(find.text('This position requires a department.'), findsOneWidget);
      final department = find.byWidgetPredicate(
        (widget) =>
            widget is AppSelectField<String> && widget.label == 'Department',
      );
      await tester.ensureVisible(department);
      await tester.tap(department);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Test Department').last);
      await tester.pumpAndSettle();
      await press(tester, 'Create account');
      expect(admin.creations, 1);
      expect(find.text('Account created'), findsOneWidget);
      expect(find.text('TemporaryTestPassword123!'), findsNothing);
      await tester.tap(find.text('Show password'));
      await tester.pumpAndSettle();
      expect(find.text('TemporaryTestPassword123!'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Staff accounts'), findsOneWidget);
      expect(find.text('TemporaryTestPassword123!'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
