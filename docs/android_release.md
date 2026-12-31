# Build EVSU Clearance for Android phones

The app is configured as **EVSU Clearance**, Android package
`ph.edu.evsu.evsu_clearance`, version **1.0.0**, build **1** (`1.0.0+1` in
`pubspec.yaml`). The package matches the Firebase Android registration. Keep it
and your signing key stable so later APKs can update the same installed app.
The launcher icons use `assets/images/evsu_logo.png`, including Android adaptive
icons with enough space around the seal. iOS icons/display name are updated too;
building iOS still requires a Mac and its own Firebase/signing setup.

These steps use Windows PowerShell. Run commands one block at a time and stop if
a command fails. Java is currently installed at `C:\Program Files\Java\jdk-21` and
the Android SDK at `C:\Android` on this computer. Adjust those paths on another PC.

## 1. Check the tools and backend

```powershell
Set-Location 'C:\Users\jetve\Downloads\evsu-clearance'
flutter doctor
flutter doctor --android-licenses
python --version
flutter pub get
```

Resolve Android toolchain errors reported by Flutter. The secret checker uses
Python 3 with only its standard library.

Before distributing, apply the current migrations and deploy the current Edge
Functions from the repository. The older "through 012" instructions were
historical. See [the system audit](system_audit_2026_12_26.md) and
[panel test script](panel_test_script.md). Building does not deploy Supabase.
`android/app/google-services.json` is present and matches the package; it is a
Firebase client configuration, not a Firebase Admin service-account key.

## 2. Choose the public app settings

Use an existing JSON file containing only `SUPABASE_URL` and
`SUPABASE_ANON_KEY` (public publishable/anon key). The script defaults to
`env/web.staging.json`, your TEST project. Production must use the fresh
production project's file when it is ready. Do not create a raw `.env` for this
build or copy any server credentials into the JSON.

## 3. Create your private release signing key (once)

Skip this step if the school already has the signing key for this package. Reuse
that key and configure its alias/passwords in step 4.

```powershell
& 'C:\Program Files\Java\jdk-21\bin\keytool.exe' -genkeypair -v -keystore "$env:USERPROFILE\evsu-clearance-release.jks" -storetype JKS -keyalg RSA -keysize 3072 -validity 10000 -alias evsu-clearance
```

The command asks for a new password, certificate details, confirmation, then the
key password. Press Enter at the key-password prompt to use the same password as
the keystore. Use the school's details. Do not paste passwords into chat or put
them in shell commands. If that keystore already exists, stop and reuse it rather
than replacing it.

Back up the keystore and passwords securely with the school. Future directly
installed APK updates require the same signing key. The private key stays on the
build computer; only its public certificate is included in the APK.

## 4. Point Android at the signing key (once)

If `android/key.properties` already exists, edit it without replacing it:

```powershell
if (-not (Test-Path android/key.properties)) { Copy-Item android/key.properties.example android/key.properties }
notepad android/key.properties
```

Replace all four values with your actual path/passwords:

```properties
storeFile=C:/Users/YOUR_WINDOWS_NAME/evsu-clearance-release.jks
storePassword=YOUR_KEYSTORE_PASSWORD
keyAlias=evsu-clearance
keyPassword=YOUR_KEY_PASSWORD
```

Use forward slashes in the path, without quotes. Enter the same password for
`keyPassword` if you accepted the default in step 3. Java properties treats `\`
as an escape, so write a literal backslash in a password as `\\`.
Git ignores the real `key.properties` and keystores. They are never app assets.
Release builds fail when signing is absent and reject the standard debug key.
Debug development builds remain available without a release keystore.

For CI, `EVSU_KEY_PROPERTIES` may point to a private properties file outside the
project. Leave that variable unset for the normal `android/key.properties` setup.

## 5. Build and verify with one command

Once the tools, public JSON and signing key are configured:

```powershell
.\scripts\build-apk.ps1
```

Optional Play upload bundle, in addition to the APK:

```powershell
.\scripts\build-apk.ps1 -AppBundle
```

Choose a different public project configuration explicitly:

```powershell
.\scripts\build-apk.ps1 -PublicConfig env/web.production.json -AppBundle
```

The script scans app inputs and repository content, runs `flutter analyze` and
all Flutter tests, requires an untracked AND ignored `android/key.properties`,
opens the real keystore using Java's properties parser, checks the alias and
private-key password, and rejects debug signing. Passwords stay in the local
properties file and are never command-line arguments or printed.

It builds with the three validated public settings, scans every APK ZIP entry,
verifies the APK signature with `apksigner`, and compares its SHA-256 certificate
fingerprint to the configured release certificate. It also checks the finished
APK's package, version, app label, icon, permissions and non-debuggable flag.
It prints the absolute path, version, size and file SHA-256 only after these pass.
`-AppBundle` also scans the AAB, verifies its JAR signature and checks its signer
against the same certificate. Do not distribute an artifact if the command fails.
The scanner detects recognized credential formats; it cannot prove absence of
all possible secret encodings.

Release shrinking is explicitly enabled in Gradle, matching Flutter's existing
default. Flutter and native plugins provide consumer keep rules; the local rule
preserves generated plugin registration. No blanket keep-all or disabling of
shrinking is used. Real-phone tests below are still required to verify runtime
camera, push and plugin paths.

If `android/key.properties` was moved outside the repo for web deployment, restore
its existing backup before this command (never generate a replacement key):

```powershell
Copy-Item -LiteralPath "$env:USERPROFILE/evsu-clearance-private/android-key.properties" -Destination android/key.properties
```

Do this only if the destination is missing. Leave it there for both Android and
web builds. The web deployment check now permits this exact Git-ignored,
untracked local file, while still blocking signing files in the uploaded website.
The Android script verifies it is ignored and never packages it.
If you used the newer photo-fix deployment instructions, your existing backup may
instead be in `evsu-clearance-private/photo-deploy-<id>/key.properties`. Restore
that same file; do not create a new keystore or overwrite an existing properties
file. The build command deliberately stops if the local signing file is missing.

APK: `build/app/outputs/flutter-apk/app-release.apk`.
Optional AAB: `build/app/outputs/bundle/release/app-release.aab`.
An AAB is uploaded to Play; it cannot be installed by tapping it on a phone.
Keep the printed SHA-256 with each distributed version.

## 6. Install on a phone

Copy `app-release.apk` to the phone, open it in Files/Downloads and allow
**Install unknown apps** for that file app when Android asks. Tap Install. This
APK does not require the phone to remain connected to your development computer.

Alternatively enable USB debugging, connect and authorize the phone, then run:

```powershell
& 'C:\Android\platform-tools\adb.exe' devices
& 'C:\Android\platform-tools\adb.exe' install -r build/app/outputs/flutter-apk/app-release.apk
```

If the same package is already installed with the old debug key, Android will
reject the different signature. Uninstall that development copy from the phone's
Settings first, then install this release. This clears that phone's local app
session/cache; Supabase request records remain on the server. Do not uninstall
for normal future releases signed with the same release key; `install -r` updates
them.

Open the installed app and check its launcher name/icon, submission and required
privacy consent, Check Status/QR, staff login and password-reset link, push
permission, Registrar actions, and CSV sharing. Complete the audit's acceptance
sequence before distributing to students.

## Later updates and logo changes

For the next release, change `pubspec.yaml` to `version: 1.0.1+2` (or your chosen
new version with a higher build number), then repeat step 5 using the same key.
If changing the logo, regenerate the checked-in Android icon files first:

```powershell
dart run flutter_launcher_icons
```

For development now, pass the same public settings:

```powershell
dart run tool/prepare_public_config.dart env/web.staging.json
flutter run --dart-define-from-file=.dart_tool/public_config.json
```

Regenerate public settings whenever the public JSON changes or after `flutter clean` (which
removes `.dart_tool`). Older guides with plain `flutter run`/build commands also
need the `--dart-define-from-file=.dart_tool/public_config.json` argument. A bare
development run opens without configured student services; release builds require
public settings and private signing.

References: [Flutter Android release guide](https://docs.flutter.dev/deployment/android),
[launcher icon tool](https://pub.dev/packages/flutter_launcher_icons), and
[Supabase API key guidance](https://supabase.com/docs/guides/api/api-keys).

## Real-phone release checklist

Verification on Dec 27, 2026: the one-command APK build completed with the existing
release key. Analysis passed; 232 Flutter tests passed (three browser-only tests
skipped), and five secret-scanner regression tests passed. R8/resource shrinking
completed and generated mapping reports. The APK's signature matched the configured
release certificate, its identity/permissions/version checks passed, and all 448
packaged files passed the recognized-secret scan. Version: `1.0.0+1`; size:
80,070,909 bytes (76.36 MiB). SHA-256:
`516C5F6BFC501F2803B9EAF93BC93EE317424F11D81683B6955885A6EB2E82C8`.
Real-phone behavior below remains to be tested; compilation is not a substitute
for camera, notification and file-picker testing on a device.
The optional bundle path also completed: its JAR signature and release certificate
match passed, and all 461 entries passed the secret scan. Bundle size: 55.86 MiB
(58,574,034 bytes); SHA-256:
`CC2A30498BC0C6CC1E273B4F13F5262319B53D6561529D53599D1B786470254B`.
Jarsigner reports the expected self-signed Android certificate/no public trust
chain; certificate equality is checked explicitly against the configured key.

- Install the release APK and check the EVSU name/logo. Update an existing release
  with `adb install -r` and confirm its session/data survive. Never replace the
  school's signing key to work around an update error.
- Start without the computer attached. Check student form lists, email code,
  submit, reference lookup, rejection/resubmission and offline/retry behavior.
- Upload/view/remove JPG, PNG and PDF proof; test gallery and file-picker permissions.
- Staff: sign in, password change, email reset link (cold and already-open app),
  profile photo/crop, PIN approval, hold/resolution, final confirmation and release.
- On Android 13+, allow notifications and test foreground/background/terminated
  push delivery and tapping a notification. Also deny permission and confirm the
  app remains usable. Test the in-app bell and logout/account switching.
- Scan QR with camera permission allowed/denied, use manual reference fallback,
  download/share QR and export/share CSV. Test Back, rotation and larger text.
- Verify with synthetic records that disabled staff and unauthorized roles cannot
  approve. Follow the panel script for the full clearance lifecycle.

Version bump: before every update change `pubspec.yaml`, for example
`version: 1.0.1+2`. The number after `+` must increase for every published build.
Keep the package name and release key stable. The script checks the built APK
version against this source value; it does not bump versions automatically.
