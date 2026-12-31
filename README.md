# EVSU Ormoc Student Clearance

Android release: run `scripts/build-apk.ps1` after the one-time signing setup in
[the Android release guide](docs/android_release.md). Add `-AppBundle` for a Play
upload bundle. The script tests, builds, verifies release signing and scans the APK.

Cloudflare staging/production deployment: use
[the deployment guide](docs/cloudflare_deployment.md) and
`scripts/deploy-web.ps1`. It includes release checks, separate Supabase projects,
cache/CSP headers, exact URL setup after deploy, smoke tests and rollback.

Current review: [December system audit, fixes and remaining requirements](docs/system_audit_2026_12_26.md).
Use the [panel demonstration and acceptance script](docs/panel_test_script.md)
for the complete workflow. Current source requires migrations through **032**;
older phase guides describe the state at the time they were written.

Application email supports Resend and Gmail SMTP. Follow the
[provider setup and Admin email test guide](docs/email_setup.md).

Flutter app for web and Android, compatible with iOS. Web is the primary platform
for staff, Registrar, and Admin. See the [Chrome setup, package audit, hosting, and
web test guide](docs/web_support.md). Staff, Registrar, and Admin share
Staff Login, complete required first-login password setup, and reach their own
home screens. Admin can create, list, deactivate, and reactivate staff accounts.
Students can request clearance and check status without an account.

Optional staff photos and the one-time post-password photo prompt require migration
016. Follow the [profile photo setup and phone tests](docs/profile_photos.md).

Role tabs, account menus, and phone test steps are described in the
[navigation guide](docs/role_navigation.md).

Compact staff lists, the five-day signatory queue, and private signatory History
are covered in the [staff lists and History guide](docs/staff_lists_and_history.md).
Apply migration 013 to enable History and its Philippine-date daily total.

For an installable Android release, follow the
[step-by-step APK and private signing guide](docs/android_release.md).
Release identity: **EVSU Clearance**, `ph.edu.evsu.evsu_clearance`, **1.0.0+1**.
The supplied EVSU seal is used for launcher icons.

Rejected requests can now be corrected from Check Status, and Admins can
reassign signatory positions. Apply migration 011 and follow the
[request recovery and position handover guide](docs/request_recovery_and_reassignment.md)
for setup and phone test steps.

Phase 2 adds a single database migration at
`supabase/migrations/202610280001_clearance_schema.sql`. See
[the database guide](docs/database_schema.md) for applying it in Supabase,
table explanations, security rules, and SQL Editor tests.

Phase 3 adds staff authentication and Admin screens. Start with the
[staff Auth and Edge Function deployment guide](docs/staff_auth_deployment.md).
Apply the second migration, deploy the three functions, and create your first
Admin as described there. Hosted migrations and deployment are not automatic.

Password recovery adds **Forgot password?**, a mobile **Set new password** screen,
and **Reset password / resend invite** on Admin staff rows. Follow the
[password reset and Android deep link guide](docs/password_recovery_setup.md)
to apply the third migration, configure email/redirect settings, deploy the
functions, and rebuild the Android app.

The [student flow guide](docs/student_flow.md) explains program/term setup,
request submission, required exit surveys, reference codes, and status timelines.

New references contain 12 random, unambiguous characters, formatted like
`EVSU-ABCD-EFGH-JKLM`. Students verify their email with a code before submission.
Status lookup uses the reference only; birthdate is not collected. Both the receipt
and status screen copy the stored reference in full. Existing legacy references
are preserved; see [student identity setup](docs/student_identity_setup.md) and
the audit report before planning any reissuance.

## Project layout

```text
lib/
  main.dart              # Startup, Supabase, Riverpod
  app.dart               # App, role routing, and session checks
  auth/                  # Login, password gate, profile, and route access
  student/               # Anonymous request form and private status timeline
  staff/                 # Staff home
  registrar/             # Registrar home
  admin/                 # Account list, creation, activation/deactivation
  analytics/
  core/
    config/              # Validated public Supabase build settings
    presentation/        # Home screen
    theme/app_theme.dart # Material 3, colors, Lora/Inter, shared styles
    widgets/             # AppCard, StatusBadge, buttons, fields, empty states, headers
assets/
  images/evsu_logo.png   # Supplied EVSU seal, also used for launcher icons
  fonts/                # Bundled Inter/Lora and their open-source licenses
```

The design tokens in [DESIGN.md](DESIGN.md) and `lib/core/theme/app_theme.dart`
define the warm canvas, EVSU maroon, typography, radii and accessible status labels.
Form fields sit directly on the page and hide character counters while keeping
length limits. Selects open a bottom sheet; choosing
Other reveals a reason box inside the sheet. Tap Done to save that reason.
Closing the sheet discards unconfirmed edits.
Lora headings and Inter body text are bundled for offline use. All component
styles live in `lib/core/theme/app_theme.dart`. The app stays in light mode.

## Configure Supabase

Open PowerShell in this folder. A blank `.env` is already present locally.
For a fresh checkout, first run:

```powershell
Copy-Item .env.example .env
```

Edit `.env` in a text editor and fill in your Supabase project URL and **public
publishable key** (or legacy **anon key**):

```dotenv
SUPABASE_URL=https://YOUR_PROJECT.supabase.co
SUPABASE_ANON_KEY=YOUR_PUBLIC_PUBLISHABLE_OR_ANON_KEY
PUBLIC_SITE_URL=https://YOUR_PUBLIC_SITE
```

The variable keeps the name `SUPABASE_ANON_KEY` for either public key format.
Never put a service-role key, Supabase secret key, or database password here.
The raw `.env` file is not bundled. Generate an allowlisted build file containing
only the three public settings; secret/service-role/user keys are rejected:

```powershell
flutter pub get
dart run tool/prepare_public_config.dart
```

Pass `--dart-define-from-file=.dart_tool/public_config.json` to every `flutter run`
or build command, including commands in older feature guides. Regenerate after
changing `.env` or running `flutter clean`. Git ignores `.env` and `.dart_tool`.
Server-only secrets belong in Supabase Edge Function secrets.

Without public settings a development run still opens, but student services and
sign-in are disabled. Release builds require the settings. Initialization
configures the client; it does not verify the credentials with a database query.
Flutter sends public student actions through rate-limited Edge Functions backed by
guarded database functions. Private application tables use Row Level Security.
Staff login uses Supabase Auth; account management requires the deployed Admin
Edge Functions. Apply migrations in order; initial phase migrations alone do not
provide the current security and workflow features.

## Run or build the website

Web and Android both read `SUPABASE_URL`, `SUPABASE_ANON_KEY` and `PUBLIC_SITE_URL` using
`String.fromEnvironment` at compile time. A plain `flutter run -d chrome` supplies
none of these values, so student services and staff sign-in are disabled. The working
Android build already received these public settings when it was compiled.

Use the git-ignored `env/web.json` for the website. It contains only the three public
values. For a fresh checkout:

```powershell
Copy-Item env/web.example.json env/web.json
```

Replace its placeholders with your project URL and public publishable/anon key.
Do not overwrite an existing configured file with the example. Then run:

```powershell
flutter run -d chrome --web-port=7357 --dart-define-from-file=env/web.json
```

Build the release website with:

```powershell
flutter build web --dart-define-from-file=env/web.json
python tool/check_release_secrets.py build/web
```

The output is `build/web`. Stop and restart Flutter after changing the JSON;
hot reload cannot replace compile-time settings. `env/web.json` survives
`flutter clean`. The `.env` file is not a Flutter asset and is never bundled.
The JSON file is a compiler input, not a deployed asset; its three public values
are included in the compiled app. Server credentials stay in Edge Functions.

To refresh the web file from your existing local `.env`, export only the validated
public settings (never pass the whole `.env` to Flutter):

```powershell
dart run tool/prepare_public_config.dart
Copy-Item .dart_tool/public_config.json env/web.json
```

Test at `http://localhost:7357`: the configuration warnings should disappear,
student form options should load, and staff sign-in should reach Supabase.
Refresh the browser and check the same behavior. In browser Network tools, verify
no `.env` or `env/web.json` asset is requested. If an Edge Function reports CORS,
ensure its existing allowed origins include `http://localhost:7357`.

## Run on an Android phone

1. Install Flutter and Android Studio (with the Android SDK). Run
   `flutter doctor` and resolve anything listed under Android toolchain.
   Accept SDK licenses with `flutter doctor --android-licenses` if prompted.
2. On the phone, enable Developer options (usually by tapping Build number
   seven times in Settings), then enable USB debugging.
3. Connect the phone by USB and accept its USB debugging authorization prompt.
4. Run these commands from this folder:

```powershell
flutter pub get
dart run tool/prepare_public_config.dart
flutter devices
flutter run -d DEVICE_ID --dart-define-from-file=.dart_tool/public_config.json
```

Replace `DEVICE_ID` with the Android device ID printed by `flutter devices`.
The first build downloads Android build tools and may take several minutes.

## Run on an Android emulator

In Android Studio, open **Device Manager**, create an Android virtual device,
and press its play button. Once it has started, run:

```powershell
flutter devices
flutter run -d EMULATOR_ID --dart-define-from-file=.dart_tool/public_config.json
```

Replace `EMULATOR_ID` with the emulator ID from the first command.
You can also list configured emulators with `flutter emulators` and start one
with `flutter emulators --launch EMULATOR_NAME`.

## Check this phase

Push and email notification setup, including Firebase, Resend, Supabase secrets,
the daily schedule, and phone tests, is in [the notification guide](docs/notifications_setup.md).
Apply migration 010 and deploy its two workers before enabling the cron jobs.

Signatory timestamp setup and test steps are in
[the timestamp guide](docs/approval_timestamps.md). Migration 009 adds and
backfills `became_actionable_at`, preserves `acted_at`, and updates the shared
workflow without changing RLS.

Executive analytics setup and phone test steps are in
[the analytics guide](docs/executive_analytics.md). Apply migration 008, then open
**Executive analytics** from the Admin or Registrar home screen.

Registrar final confirmation setup and phone test steps are in
[the final confirmation guide](docs/registrar_final_confirmation.md). Apply
migration 007 before testing final completion against Supabase.

Staff dashboard setup and phone test steps are in
[the staff dashboard guide](docs/staff_dashboard.md). Apply its new migration
before testing staff approvals or rejections against Supabase.

Registrar verification setup and phone test steps are in
[the Registrar guide](docs/registrar_verification.md). Apply its new migration
before testing Verify or Reject against Supabase.

```powershell
flutter analyze
flutter test
```

On your device, confirm the EVSU logo appears in the app bar and home
screen and the heading reads "EVSU Ormoc Student Clearance". The Student button
opens the request form, Check Status opens reference-number lookup,
and Staff Login opens the email/password form.
Scroll if needed on a small phone. Missing public build settings should show a
setup notice and disable sign-in rather than prevent startup. Follow the Phase 3 guide
for account creation and password-change tests against your deployed project.

## iPhone / iOS simulator

iOS source files are included. Building or running iOS requires a Mac with
Xcode and the Flutter iOS toolchain; Windows cannot build the iPhone app.
On a Mac, run `flutter doctor`, `flutter pub get`, start an iOS simulator or
connect a signed iPhone, prepare the public settings, then use `flutter devices`
and `flutter run -d DEVICE_ID --dart-define-from-file=.dart_tool/public_config.json`.

Student verification and deployment: [student identity setup](docs/student_identity_setup.md).

For the current password reset/invite templates, staff email changes, and the exact
staging rollout, see [Staff account recovery](docs/staff_account_recovery.md).
