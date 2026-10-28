# EVSU Ormoc Student Clearance

Android-first Flutter app, compatible with iOS. Staff, Registrar, and Admin share
Staff Login, complete required first-login password setup, and reach their own
home screens. Admin can create, list, deactivate, and reactivate staff accounts.
The Student button remains a placeholder for its later phase.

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

## Project layout

```text
lib/
  main.dart              # Startup, Supabase, Riverpod
  app.dart               # App, role routing, and session checks
  auth/                  # Login, password gate, profile, and route access
  student/               # Reserved for a later phase
  staff/                 # Staff home
  registrar/             # Registrar home
  admin/                 # Account list, creation, activation/deactivation
  analytics/
  core/
    config/              # Supabase .env loading
    presentation/        # Home screen
    theme/app_theme.dart # Material 3, colors, Poppins, shared styles
    widgets/             # StatusChip, SectionCard, PrimaryButton, EvsuLogo
assets/
  images/evsu_logo.png   # Clearly marked placeholder; replace with official PNG
  fonts/                # Bundled Poppins and its open-source license
```

The provisional palette is maroon #800000, gold #C9A227, background #FAFAFA,
and text #212121. Confirm exact brand colors when the real logo is supplied.
Status chips pair green/amber/red/gray with a label and icon. Cards have 12px
rounded corners; primary buttons are at least 56px tall.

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
```

The variable keeps the name `SUPABASE_ANON_KEY` for either public key format.
Never put a service-role key, Supabase secret key, or database password here.
Flutter assets, including `.env`, can be read from an installed app; this file
is for public client configuration, not secrets. Git ignores `.env`.
Server-only secrets belong in Supabase Edge Function secrets in later phases.

With blank values the home screen still opens and displays a preview notice.
After changing `.env`, stop the running app and run it again. Initialization
configures the client; it does not verify the credentials with a database query.
Flutter does not yet submit or read clearance requests. The Phase 2 migration
creates database tables and guarded workflow functions when you apply it to
Supabase. All its tables have Row Level Security enabled. Staff login uses Supabase
Auth now; account management also requires the deployed Phase 3 Edge Functions.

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
flutter devices
flutter run -d DEVICE_ID
```

Replace `DEVICE_ID` with the Android device ID printed by `flutter devices`.
The first build downloads Android build tools and may take several minutes.

## Run on an Android emulator

In Android Studio, open **Device Manager**, create an Android virtual device,
and press its play button. Once it has started, run:

```powershell
flutter devices
flutter run -d EMULATOR_ID
```

Replace `EMULATOR_ID` with the emulator ID from the first command.
You can also list configured emulators with `flutter emulators` and start one
with `flutter emulators --launch EMULATOR_NAME`.

## Check this phase

```powershell
flutter analyze
flutter test
```

On your device, confirm the placeholder logo appears in the app bar and home
screen and the heading reads "EVSU Ormoc Student Clearance". The Student button
shows its later-phase message, while Staff Login opens the email/password form.
Scroll if needed on a small phone. Blank `.env` values should show the preview
notice and disable sign-in rather than prevent startup. Follow the Phase 3 guide
for account creation and password-change tests against your deployed project.

## iPhone / iOS simulator

iOS source files are included. Building or running iOS requires a Mac with
Xcode and the Flutter iOS toolchain; Windows cannot build the iPhone app.
On a Mac, run `flutter doctor`, `flutter pub get`, start an iOS simulator or
connect a signed iPhone, then use `flutter devices` and `flutter run -d DEVICE_ID`.
