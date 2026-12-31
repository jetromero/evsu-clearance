import 'dart:async';
import 'dart:convert';

import 'package:evsu_clearance/app.dart';
import 'package:evsu_clearance/auth/application/auth_controller.dart';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/domain/recovery_links.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:evsu_clearance/core/notifications/notification_service.dart';
import 'package:evsu_clearance/core/theme/app_theme.dart';
import 'package:evsu_clearance/core/utils/app_haptics.dart';
import 'package:evsu_clearance/core/utils/file_export.dart';
import 'package:evsu_clearance/profile/presentation/photo_picker.dart';
import 'package:evsu_clearance/requests/data/request_detail_repository.dart';
import 'package:evsu_clearance/student/domain/student_clearance.dart';
import 'package:evsu_clearance/student/presentation/request_timeline.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:evsu_clearance/core/widgets/responsive_layout.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'support/browser_probe.dart';
import 'support/fake_repositories.dart';

class _BrowserPhotoPicker extends ImagePickerPlatform {
  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => XFile.fromData(
    img.encodePng(img.Image(width: 640, height: 480)),
    mimeType: 'image/png',
    name: 'test.png',
  );
  // getLostData deliberately throws: it must never be called by web code,
  // even when Chrome is running on an Android phone.
}

List<String> capturePageTitles(WidgetTester tester) {
  final titles = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'SystemChrome.setApplicationSwitcherDescription') {
        titles.add((call.arguments as Map)['label'] as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return titles;
}

void main() {
  testWidgets(
    'Pushed Notifications updates the browser title and Back restores it',
    (tester) async {
      final titles = capturePageTitles(tester);
      final auth = FakeAuthRepository(
        profile: testProfile(role: StaffRole.admin),
        signedIn: true,
      );
      addTearDown(auth.events.close);
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [authRepositoryProvider.overrideWithValue(auth)],
          child: const ClearanceApp(initialLocation: '/admin/setup'),
        ),
      );
      await tester.pumpAndSettle();
      final router = GoRouter.of(tester.element(find.byType(Navigator).last));
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpAndSettle();
      final rail = tester.state(find.byType(SideNavRail));
      router.push('/notifications');
      await tester.pumpAndSettle();
      if (kIsWeb) {
        final route = ModalRoute.of(
          tester.element(find.text('Notifications')),
        )!;
        expect(route.transitionDuration, Duration.zero);
      }
      if (kIsWeb) expect(titles.last, 'Notifications | EVSU Clearance');
      router.pop();
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(SideNavRail)), same(rail));
      if (kIsWeb) expect(titles.last, 'Setup | EVSU Clearance');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  test('Password reset always uses the configured public site', () {
    final base = Uri.parse('https://clearance.example.edu/auth/login');
    expect(
      passwordResetRedirectFor(publicSiteUrl: 'https://clearance.example.edu'),
      'https://clearance.example.edu/auth/reset-password',
    );
    expect(
      passwordResetRedirectFor(publicSiteUrl: 'https://clearance.example.edu'),
      'https://clearance.example.edu/auth/reset-password',
    );
    expect(
      isBrowserPasswordResetLink(
        Uri.parse('https://evil.invalid/auth/reset-password'),
        base,
      ),
      isFalse,
    );
    expect(
      isBrowserPasswordResetLink(
        Uri.parse(
          'https://clearance.example.edu/auth/reset-password#access_token=example',
        ),
        base,
      ),
      isTrue,
    );
  });

  testWidgets(
    'Refreshing a detail URL restores the session and reloads by ID',
    (tester) async {
      final titles = capturePageTitles(tester);
      final profile = testProfile(role: StaffRole.admin);
      final auth = FakeAuthRepository(profile: profile, signedIn: true)
        ..pendingProfile = Completer<StaffProfile?>();
      addTearDown(auth.events.close);
      String? loadedId;
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            authRepositoryProvider.overrideWithValue(auth),
            requestDetailProvider.overrideWith((ref, id) async {
              loadedId = id;
              return {
                'id': id,
                'student_name': 'Browser Test Student',
                'student_id': '2026-001',
                'reference_code': 'EVSU-ABCD-EFGH-JKLM',
                'status': 'completed',
                'student_type_code': 'graduating',
                'programs': {'name': 'Test Program'},
                'academic_terms': {'name': 'Test Term'},
                'clearance_approvals': [],
              };
            }),
          ],
          child: const ClearanceApp(
            initialLocation: '/admin/request-detail?id=request-123',
          ),
        ),
      );
      await tester.pump();
      expect(loadedId, isNull);
      auth.pendingProfile!.complete(profile);
      await tester.pumpAndSettle();
      expect(loadedId, 'request-123');
      expect(find.text('Browser Test Student'), findsOneWidget);
      final router = GoRouter.of(tester.element(find.byType(Scaffold)));
      expect(
        router.routeInformationProvider.value.uri.toString(),
        '/admin/request-detail?id=request-123',
      );
      if (kIsWeb) expect(titles.last, 'Request details | EVSU Clearance');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Unknown public link shows a friendly page with a working Home action',
    (tester) async {
      final titles = capturePageTitles(tester);
      final auth = FakeAuthRepository();
      addTearDown(auth.events.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(auth)],
          child: const ClearanceApp(initialLocation: '/missing-page'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Page not found'), findsOneWidget);
      if (kIsWeb) expect(titles.last, 'Page not found | EVSU Clearance');
      await tester.tap(find.text('Go to Home'));
      await tester.pumpAndSettle();
      expect(find.text('Need a clearance?'), findsOneWidget);
      if (kIsWeb) expect(titles.last, 'Home | EVSU Clearance');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Browser export preserves filename and CSV contents', (
    tester,
  ) async {
    final csv = '\uFEFF"Name"\r\n"Peña, Ana"\r\n';
    final result = await tester.runAsync(
      () => captureDownload(
        () => exportFile(
          bytes: utf8.encode(csv),
          filename: 'evsu-requests.csv',
          mimeType: 'text/csv',
          sharePositionOrigin: Rect.zero,
        ),
      ),
    );
    expect(result!.filename, 'evsu-requests.csv');
    // Fetch's UTF-8 decoder consumes the BOM; the downloaded file retains it.
    expect(result.content, csv.substring(1));
    await tester.pump(const Duration(seconds: 61));
  }, skip: !kIsWeb);

  testWidgets('Web push and haptics do not call native plugins', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await AppHaptics.lightImpact();
    await NotificationService.instance.initialize(null);
    await NotificationService.instance.registerStaff(newLogin: true);
    expect(await NotificationService.instance.requestToken(), isNull);
    expect(
      calls.where((call) => call.method == 'HapticFeedback.vibrate'),
      isEmpty,
    );
  }, skip: !kIsWeb);

  testWidgets('Completed QR paints in Chrome using only the reference', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            child: RequestTimeline(
              request: StudentRequest({
                'request_id': 'request-1',
                'reference_code': 'EVSU-ABCD-EFGH-JKLM',
                'status': 'completed',
                'program': 'Test Program',
                'academic_term': 'Test Term',
                'completed_at': '2026-12-20',
                'qr_eligible': true,
                'qr_content': 'EVSU-ABCD-EFGH-JKLM',
                'steps': [],
                'history': [],
              }),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Browser photo selection crops to a small square JPEG on Android Chrome too',
    (tester) async {
      final originalPicker = ImagePickerPlatform.instance;
      ImagePickerPlatform.instance = _BrowserPhotoPicker();
      addTearDown(() {
        ImagePickerPlatform.instance = originalPicker;
      });
      final auth = FakeAuthRepository(profile: testProfile(), signedIn: true);
      addTearDown(auth.events.close);
      Uint8List? photo;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(auth)],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    photo = await chooseProfilePhoto(context);
                  },
                  child: const Text('Choose photo'),
                ),
              ),
            ),
          ),
        ),
      );
      // This isolated picker host has no account screen to start Auth for it.
      final container = ProviderScope.containerOf(
        tester.element(find.text('Choose photo')),
      );
      container.read(authControllerProvider);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Choose photo'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(find.text('Crop profile photo'), findsOneWidget);
      // Allow the browser's image decoder to deliver its first frame.
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        if (tester.widget<FilledButton>(find.byType(FilledButton)).onPressed !=
            null) {
          break;
        }
      }
      await tester.runAsync(() async {
        await tester.tap(find.text('Use photo'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(photo, isNotNull);
      final decoded = img.decodeJpg(photo!)!;
      expect((decoded.width, decoded.height), (512, 512));
      expect(photo!.length, lessThan(300 * 1024));
      expect(tester.takeException(), isNull);
    },
    skip: !kIsWeb,
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
