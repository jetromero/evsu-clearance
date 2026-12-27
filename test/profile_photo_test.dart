import 'dart:async';
import 'dart:typed_data';

import 'package:evsu_clearance/auth/application/auth_controller.dart';
import 'package:evsu_clearance/auth/data/auth_repository.dart';
import 'package:evsu_clearance/auth/domain/staff_profile.dart';
import 'package:evsu_clearance/core/theme/app_theme.dart';
import 'package:evsu_clearance/core/utils/app_error.dart';
import 'package:evsu_clearance/profile/data/profile_photo_repository.dart';
import 'package:evsu_clearance/profile/presentation/photo_picker.dart';
import 'package:evsu_clearance/profile/presentation/profile_photo_prompt.dart';
import 'package:evsu_clearance/profile/presentation/profile_photo_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'support/fake_repositories.dart';

StaffProfile photoProfile({
  bool mustChange = false,
  bool prompted = false,
  String? path,
}) => StaffProfile(
  id: 'photo-user',
  fullName: 'Photo Staff',
  email: 'photo@example.invalid',
  role: StaffRole.staff,
  isActive: true,
  mustChangePassword: mustChange,
  promptedForPhoto: prompted,
  photoPath: path,
);

class _Auth extends FakeAuthRepository {
  _Auth({bool mustChange = false})
    : super(profile: photoProfile(mustChange: mustChange), signedIn: true);
  @override
  Future<void> changeFirstPassword(
    String currentPassword,
    String newPassword,
  ) async {
    profile = photoProfile();
  }
}

class _Photos implements ProfilePhotoRepository {
  _Photos(this.auth);
  final _Auth auth;
  bool claimed = false, failUpload = false;
  int prompts = 0, uploads = 0, removals = 0;
  Completer<void>? pending;
  @override
  Future<bool> claimPrompt() async {
    prompts++;
    if (claimed) return false;
    claimed = true;
    auth.profile = photoProfile(prompted: true);
    return true;
  }

  @override
  Future<void> upload(
    String ownerId,
    Uint8List jpeg, {
    String? previousPath,
  }) async {
    uploads++;
    if (pending != null) await pending!.future;
    if (failUpload) throw const AppException('Upload failed.');
    auth.profile = photoProfile(prompted: true, path: '$ownerId/1.jpg');
  }

  @override
  Future<void> remove(String ownerId, String path) async {
    removals++;
    auth.profile = photoProfile(prompted: true);
  }

  @override
  Future<String> signedUrl(String path) async =>
      'https://example.invalid/$path';
}

Future<ProviderContainer> _mount(
  WidgetTester tester,
  _Auth auth,
  _Photos photos, {
  Future<Uint8List?> Function(BuildContext)? picker,
  Widget? child,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        profilePhotoRepositoryProvider.overrideWithValue(photos),
        chooseProfilePhotoProvider.overrideWithValue(
          picker ?? (_) async => null,
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: ProfilePhotoPromptHost(
          child: Scaffold(body: child ?? const Text('Work queue')),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(ProfilePhotoPromptHost)),
  );
}

void main() {
  test('Photos become 512px square JPEGs under 300KB', () {
    final source = img.Image(width: 700, height: 900);
    for (var y = 0; y < source.height; y++) {
      for (var x = 0; x < source.width; x++) {
        source.setPixelRgb(
          x,
          y,
          (x * 43 + y * 17) % 256,
          (x * y) % 256,
          (y * 31) % 256,
        );
      }
    }
    final jpeg = encodeProfilePhoto(prepareCropImage(img.encodePng(source)));
    final decoded = img.decodeJpg(jpeg)!;
    expect(decoded.width, 512);
    expect(decoded.height, 512);
    expect(jpeg.length, lessThan(300 * 1024));
    expect(
      () => encodeProfilePhoto(Uint8List(3)),
      throwsA(isA<AppException>()),
    );
  });

  testWidgets(
    'Prompt waits for password setup and re-login; Skip persists across restart',
    (tester) async {
      final auth = _Auth(mustChange: true);
      addTearDown(auth.events.close);
      final photos = _Photos(auth);
      final container = await _mount(tester, auth, photos);
      expect(photos.prompts, 0);
      await container
          .read(authControllerProvider.notifier)
          .completePasswordChange('old', 'new');
      await tester.pumpAndSettle();
      expect(find.text('Add a profile photo (optional)'), findsNothing);
      await container
          .read(authControllerProvider.notifier)
          .signIn('photo@example.invalid', 'new');
      await tester.pumpAndSettle();
      expect(find.text('Add a profile photo (optional)'), findsOneWidget);
      expect(photos.prompts, 1);
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await _mount(tester, auth, photos);
      expect(find.text('Add a profile photo (optional)'), findsNothing);
      expect(photos.prompts, 1);
    },
  );

  testWidgets(
    'Gallery cancel keeps Skip available; upload blocks duplicate actions and closes prompt',
    (tester) async {
      final auth = _Auth();
      addTearDown(auth.events.close);
      final photos = _Photos(auth);
      var picks = 0;
      await _mount(
        tester,
        auth,
        photos,
        picker: (_) async => ++picks == 1 ? null : Uint8List.fromList([1]),
      );
      await tester.tap(find.text('Choose photo'));
      await tester.pumpAndSettle();
      expect(photos.uploads, 0);
      expect(find.text('Skip'), findsOneWidget);
      photos.pending = Completer<void>();
      await tester.tap(find.text('Choose photo'));
      await tester.pump();
      expect(
        tester
            .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Skip'))
            .onPressed,
        isNull,
      );
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      expect(photos.uploads, 1);
      photos.pending!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Add a profile photo (optional)'), findsNothing);
      expect(auth.profile!.photoPath, 'photo-user/1.jpg');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Failed upload offers retry and remains skippable', (
    tester,
  ) async {
    final auth = _Auth();
    addTearDown(auth.events.close);
    final photos = _Photos(auth)..failUpload = true;
    await _mount(
      tester,
      auth,
      photos,
      picker: (_) async => Uint8List.fromList([1]),
    );
    await tester.tap(find.text('Choose photo'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining("We couldn't upload your photo."),
      findsOneWidget,
    );
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(auth.profile!.promptedForPhoto, isTrue);
    expect(find.text('Add a profile photo (optional)'), findsNothing);
  });

  testWidgets(
    'Signing out closes the prompt and ignores an unfinished picker',
    (tester) async {
      final auth = _Auth();
      addTearDown(auth.events.close);
      final photos = _Photos(auth);
      final pendingPick = Completer<Uint8List?>();
      final container = await _mount(
        tester,
        auth,
        photos,
        picker: (_) => pendingPick.future,
      );
      await tester.tap(find.text('Choose photo'));
      await tester.pump();
      await container.read(authControllerProvider.notifier).signOut();
      await tester.pumpAndSettle();
      expect(find.text('Add a profile photo (optional)'), findsNothing);
      pendingPick.complete(Uint8List.fromList([1]));
      await tester.pumpAndSettle();
      expect(photos.uploads, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Profile removal requires confirmation and does not reset the prompt',
    (tester) async {
      final auth = _Auth()
        ..profile = photoProfile(prompted: true, path: 'photo-user/1.jpg');
      addTearDown(auth.events.close);
      final photos = _Photos(auth);
      await _mount(
        tester,
        auth,
        photos,
        child: ProfilePhotoControls(profile: auth.profile!),
      );
      await tester.tap(find.text('Remove photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(photos.removals, 0);
      await tester.tap(find.text('Remove photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(photos.removals, 1);
      expect(auth.profile!.photoPath, isNull);
      expect(photos.prompts, 0);
    },
  );
}
