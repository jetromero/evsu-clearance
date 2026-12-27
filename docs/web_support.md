# Flutter web support

This phase enables the existing app in Chrome without changing its layouts or
styles. Android keeps native sharing, haptics, gallery/crop behavior, and push.
The later desktop design work is separate.

## Run in Chrome

Open PowerShell in the project folder:

```powershell
flutter pub get
flutter run -d chrome
```

That command opens a preview. To use the real Supabase project, prepare the
existing public configuration and pass it to Flutter:

```powershell
dart run tool/prepare_public_config.dart
flutter run -d chrome --web-port 7357 --dart-define-from-file=.dart_tool/public_config.json
```

Only the Supabase URL and public publishable/anon key enter the website. The raw
`.env` file is not bundled. Never put server keys in build defines. A fixed port
keeps the browser session, password-reset allowlist, and CORS configuration stable.
Use `localhost` consistently: `127.0.0.1` is a different browser origin.

## Browser and Supabase setup

1. In Supabase **Authentication > URL Configuration**, allow the exact reset URL
   `http://localhost:7357/auth/reset-password` for local testing and
   `https://YOUR_SITE/auth/reset-password` for the deployed website. Keep the
   existing mobile callback `ph.edu.evsu.clearance://auth/reset-password`.
2. Set the Supabase Edge Function secret `ALLOWED_WEB_ORIGINS` to a comma-separated
   list of exact trusted origins, for example
   `http://localhost:7357,https://YOUR_SITE`. No paths, trailing slashes, or `*`.
   Include `http://127.0.0.1:7357` separately only if you actually use it.
3. To make **Admin > Reset password / resend invite** emails open in a browser,
   set `STAFF_PASSWORD_RESET_REDIRECT` to
   `https://YOUR_SITE/auth/reset-password` (or the local reset URL for testing).
   When unset, Admin-sent mail keeps the existing mobile callback. A reset from
   **Forgot password?** automatically returns to the website that sent it on web
   and to the existing app callback on Android.
4. Deploy the updated functions after setting these secrets:

   ```powershell
   supabase functions deploy admin-create-staff
   supabase functions deploy admin-set-staff-active
   supabase functions deploy complete-password-change
   supabase functions deploy admin-reset-staff-password
   supabase functions deploy complete-password-recovery
   ```

These are deployment instructions; this phase does not modify the hosted project.
The shared function handler now returns CORS headers only for allowed origins,
including preflight and error responses. Requests from other websites are rejected
before privileged clients are created. Android requests have no Origin header and
keep working. Supabase Auth, database, Storage, and Realtime use their SDK endpoints.

The existing database migrations and other service setup still apply. This phase
does not replace the student workflow or implement future project features.

## Routing, refresh, titles, and icons

URLs use paths such as `/student/status`, with no `#/`. Flutter's development
server already sends the app for a refreshed path. On production hosting, every
non-file path must fall back to `index.html`; otherwise a refresh will return the
hosting provider's 404 before Flutter starts. See [Flutter's URL strategy guide](https://docs.flutter.dev/ui/navigation/url-strategies).

The supplied `web/_redirects` is copied into the build for hosts that support that
format, including Netlify and Cloudflare Pages. For nginx, use:

```nginx
location / {
    try_files $uri $uri/ /index.html;
}
```

For Firebase Hosting, configure a single-page app rewrite from `**` to
`/index.html`. Serve `index.html` without long-lived caching so deployments update
correctly. The instructions assume the site is hosted at the domain root.

The URL is retained while the stored staff session and profile load. Executive
request pages include only the request ID in the URL, then reload current details
through the existing authorized backend. Student lookup credentials and form drafts
remain in memory; refreshing those forms clears the input. Browser Back/Forward
and direct links follow the existing role checks.

Each route updates the browser title. Unknown URLs show a friendly Page not found
screen with Back and Go to Home actions. The favicon and install icons use the
supplied EVSU seal. To regenerate them after replacing the seal:

```powershell
dart run tool/prepare_web_icons.dart
```

## Package audit

The installed versions in `pubspec.lock` were checked against their source and
plugin declarations. No runtime package needed replacing or upgrading.

| Direct dependency | Version | Web behavior |
| --- | --- | --- |
| flutter | SDK | Flutter web renderer; same app code. |
| flutter_web_plugins | SDK | Path URL strategy; native implementation is a no-op. |
| web | 1.1.1 | Browser Blob and download APIs, imported conditionally. |
| supabase_flutter | 2.18.3 | Web supported; restores session using browser storage. |
| flutter_riverpod | 3.3.2 | Portable Flutter/Dart state management. |
| go_router | 17.2.3 | Web routes, history, deep links, and unknown-route handling. |
| fl_chart | 1.3.0 | Flutter canvas charts; web supported. |
| google_fonts | 8.1.0 | Bundled fonts; runtime fetching already disabled. Its transitive path_provider is bypassed on web. |
| app_links | 6.4.1 | Has app_links_web. Web callbacks are captured before the startup splash; native links retain the existing listener. |
| qr_flutter | 4.1.0 | Flutter painter; QR displays on web and contains only the reference. |
| connectivity_plus | 6.1.5 | Has a web implementation; connectivity remains a hint, with existing request error handling. |
| firebase_core | 4.0.0 | Has web support, but Firebase initialization is skipped on web. |
| firebase_messaging | 16.0.0 | Has web support, but permission/token registration is skipped on web. No web push worker is added. |
| share_plus | 11.1.0 | Web supported; CSV deliberately uses a browser download. Native share behavior is retained. |
| image_picker | 1.2.1 | Uses image_picker_for_web and reads XFile bytes. Android-only lost-data recovery is guarded against web use. |
| crop_your_image | 2.0.0 | Flutter crop UI supports mouse/touch on web; no native crop plugin. |
| image | 4.5.4 | Portable byte-based image processing. Cropped profile photos remain 512px JPEGs under 300KB without source metadata. |

Development-only packages: `flutter_test` supplies VM and Chrome tests;
`flutter_lints` is static analysis; `flutter_launcher_icons` runs on the development
computer; `image_picker_platform_interface` supplies the photo-picker test double.
None is a runtime web platform dependency.

There are no `dart:io` imports in `lib/`. Tool scripts may use it on the developer
computer. CSV uses conditional imports to keep browser APIs out of mobile builds.
Haptics go through a shared helper that does nothing on web. Email and the staff
bell retain their existing behavior.

Publisher references for the browser-facing packages:
[image_picker](https://pub.dev/packages/image_picker/versions/1.2.1),
[crop_your_image](https://pub.dev/packages/crop_your_image/versions/2.0.0), and
[share_plus](https://pub.dev/packages/share_plus/versions/11.1.0).

## Automated checks

```powershell
flutter analyze
flutter test
dart run tool/prepare_web_tests.dart
flutter test test/web_platform_test.dart --platform chrome --timeout 45s
flutter build web --dart-define-from-file=.dart_tool/public_config.json
```

The browser-test helper works around Flutter 3.35's Windows test-server CanvasKit
path issue by copying the installed SDK rendering files into `test/canvaskit/`.
That generated folder is ignored by Git and is never an app asset. It is safe to
remove after testing. The helper does not modify the Flutter SDK.

The Chrome tests cover session restoration at a detail URL, titles sent to the
browser, the unknown-page action, a CSV download's filename/content, no web push or
haptics, QR painting, and picking/cropping a photo with Android browser detection.
The photo test substitutes file selection, then runs the real image/crop pipeline.
It does not upload a real staff photo or use a live staff account.

## What to test manually

1. Open Home, Request clearance, Check status, and Staff login. Check the EVSU tab
   icon and changing page title. Existing layouts should look the same.
2. Use browser Back and Forward. Open `/student/status` directly and press refresh.
   It should stay on Check status. Open `/not-a-real-page`; use Go to Home.
3. Sign in with each staff role, select a non-default tab, then refresh. You should
   remain signed in on that tab. Open a request, refresh, and check that its details
   reload. Log out and confirm protected pages require sign-in.
4. In Profile, choose a JPG or PNG, move/resize the crop, then use the photo. Test
   Cancel and replacing/removing a photo. Try this in Android Chrome as well.
5. On a completed student request, check the QR and copy its reference. Scan the
   QR using a phone; it should contain only the stored reference.
6. As Admin or Registrar, export the request list and analytics. Chrome should
   download a correctly named CSV. Open it and check names with accents and the
   selected term/filter. Exporting should remain disabled while busy.
7. Test Forgot password from Chrome after configuring the Supabase redirects.
   Open the email in the same browser, set a password, then sign in again. Test an
   expired link too. Test Admin-sent reset mail with the configured website URL.
8. Refresh a deployed nested URL after configuring the host fallback. Test the
   offline banner using Chrome DevTools' offline mode, then reconnect and Retry.
9. On Android, check gallery/crop, share-sheet CSV export, light haptics, existing
   push notifications, password-reset deep links, and Back navigation.

Real email delivery, server deployment, and Android hardware checks require the
school's configured services and a connected phone.
