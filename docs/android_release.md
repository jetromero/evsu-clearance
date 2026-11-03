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

Before distributing the app, apply the database migrations through **012**, deploy
the account/password and notification Edge Functions, and complete the phone
checks in [the audit report](app_audit_2026_11_03.md). Building an APK does not deploy
Supabase changes. Confirm the school's Firebase client file is present at
`android/app/google-services.json` for push notifications.

## 2. Prepare only the public app settings

Keep the existing `.env`. If creating a fresh checkout, create it once:

```powershell
if (-not (Test-Path .env)) { Copy-Item .env.example .env }
notepad .env
```

Set `SUPABASE_URL` to your project's HTTPS URL and `SUPABASE_ANON_KEY` to the
**publishable** key (or a legacy **anon** key). Never use a secret/service-role key,
database password, Firebase service-account key, SMTP key or notification worker
secret. Those belong in Supabase secrets on the server.

```powershell
dart run tool/prepare_public_config.dart
python tool/check_release_secrets.py
```

The first command creates `.dart_tool/public_config.json` with exactly those two
public settings. It rejects secret/service-role/user JWT keys and never prints
the values. Other `.env` entries are ignored. Neither the raw `.env` file nor
signing files are Flutter assets. The app reads public settings from Dart defines.
Publishable/anon keys and Firebase's Android client API key are expected to be
extractable from an APK; access to records is enforced by RLS and server checks.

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

## 5. Build and check the release APK

```powershell
flutter pub get
dart run tool/prepare_public_config.dart
python tool/check_release_secrets.py
flutter analyze
flutter test
flutter build apk --release --dart-define-from-file=.dart_tool/public_config.json
python tool/check_release_secrets.py build/app/outputs/flutter-apk/app-release.apk
```

The APK is:

```text
C:\Users\jetve\Downloads\evsu-clearance\build\app\outputs\flutter-apk\app-release.apk
```

This single APK supports Flutter's default Android architectures and is the
easiest file to distribute directly. Only distribute it after both secret checks
pass. The checker searches source app inputs and packaged APK files for known
secret formats, service-role JWTs, private keys and accidentally bundled `.env` or
keystores; it reports filenames/reasons without revealing credential values.

Optional signature and package inspection on this computer:

```powershell
& 'C:\Android\build-tools\36.0.0\apksigner.bat' verify --verbose --print-certs build/app/outputs/flutter-apk/app-release.apk
& 'C:\Android\build-tools\36.0.0\aapt.exe' dump badging build/app/outputs/flutter-apk/app-release.apk
```

Check package `ph.edu.evsu.evsu_clearance`, version `1.0.0`, version code `1`, label
`EVSU Clearance`, and your signing certificate rather than `Android Debug`.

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
dart run tool/prepare_public_config.dart
flutter run --dart-define-from-file=.dart_tool/public_config.json
```

Regenerate public settings whenever `.env` changes or after `flutter clean` (which
removes `.dart_tool`). Older guides with plain `flutter run`/build commands also
need the `--dart-define-from-file=.dart_tool/public_config.json` argument. A bare
development run opens without configured student services; release builds require
public settings and private signing.

References: [Flutter Android release guide](https://docs.flutter.dev/deployment/android),
[launcher icon tool](https://pub.dev/packages/flutter_launcher_icons), and
[Supabase API key guidance](https://supabase.com/docs/guides/api/api-keys).

## Verification completed during preparation

- `flutter analyze`: no issues; `flutter test`: all 103 tests passed.
- Public-config CLI checks passed: extra server settings excluded, secret key
  rejected, stale settings removed, and credential values absent from errors.
- Four secret-checker regression tests passed; source scan passed on 135 app files.
- An actual release build without signing failed with the intended setup message.
- Android's release validation task rejected both missing public settings and a
  synthetic privileged key.
- A full release build with a temporary verification key succeeded (54.4 MB).
  Android tools verified the APK signature, label, package, version and three CPU
  architectures. The APK scan passed on all 435 packaged files.
- The temporary private key/properties were deleted. The verification APK was
  moved outside the distribution folder and is not the school's release artifact.
  Complete steps 3–5 with the school's key to create the APK you distribute.

Real-phone installation, notification delivery and the hosted acceptance flow
still need the device checks above. No signing passwords or server keys were
requested or added to app assets.
