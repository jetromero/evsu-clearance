# Password reset email and mobile links

Staff Login now has **Forgot password?**. Admin staff rows have **Reset password / resend invite**. Both lead to **Set new password**, followed by a fresh email/password sign-in. This also completes first-login setup for a staff member who lost their temporary password.

“Resend invite” sends a fresh password setup/recovery email for the existing account. It does not create a duplicate account, resend the old temporary password, or change the current password when the email is sent. Account creation still shows a temporary password once; the Admin can then use this new button to send a setup email.

The code and migration are prepared locally. Complete the hosted Supabase steps below before testing email delivery.

## 1. Apply the new migration

1. Open your Supabase project → **SQL Editor → New query**.
2. Open `supabase/migrations/202610280003_password_recovery.sql` in VS Code.
3. Copy the entire file into the SQL Editor and click **Run** once.

This assumes migrations `202610280001_clearance_schema.sql` and `202610280002_staff_account_management.sql` have already run. If starting a new project, apply all three in numerical order. Do not rerun the original schema on an existing database.

The new migration limits a recovery session to password setup and reading its own staff profile. It prevents clearance access, workflow actions, and Admin management until a fresh password sign-in. It does not delete data or change existing passwords.

## 2. Set the Supabase redirect URL

1. Open **Authentication → URL Configuration**.
2. Under **Redirect URLs**, choose **Add URL**.
3. Paste this exact value, with no trailing slash:

   ```text
   ph.edu.evsu.clearance://auth/reset-password
   ```

4. Save the URL. Keep your existing **Site URL**; it is a fallback, and is not a replacement for adding this exact callback under Redirect URLs.
5. Under **Authentication → Email Templates → Reset password**, keep the link using Supabase's confirmation placeholder:

   ```html
   <a href="{{ .ConfirmationURL }}">Set your EVSU Clearance password</a>
   ```

   Do not replace the email button with the bare app URL or `{{ .RedirectTo }}`. Supabase must first verify the one-time email link, then redirect into the app with the recovery credentials. If your template was previously customized to use a website-only recovery flow, restore the confirmation URL for this mobile flow.
6. Keep public self-sign-up disabled in **Authentication → Sign In / Providers**. Staff accounts continue to be created by an Admin.

The local `supabase/config.toml` includes this redirect too. Editing that file does **not** update hosted dashboard settings. See Supabase's [redirect URL guide](https://supabase.com/docs/guides/auth/redirect-urls) and [email templates guide](https://supabase.com/docs/guides/auth/auth-email-templates).

## 3. Configure email delivery

1. Open **Authentication → Email / SMTP Settings** (the dashboard label may vary).
2. For real staff addresses, configure a custom SMTP provider, sender address/name, host, port, username, and SMTP password.
3. Complete any sender/domain verification required by that email provider, and save.
4. Keep SMTP credentials in Supabase only. Neither SMTP credentials nor the service-role key belong in Flutter's `.env`.

Supabase's default email service is limited to authorized project team addresses and has low sending limits; it is not intended for sending to your whole staff directory. Configure SMTP before testing ordinary staff accounts. See [Supabase SMTP setup](https://supabase.com/docs/guides/auth/auth-smtp).

## 4. Deploy the Edge Functions

Open PowerShell in the project folder. Sign in to the Supabase CLI if needed:

```powershell
cd C:\Users\jetve\Downloads\evsu-clearance
npx.cmd --yes supabase@latest login
```

Replace `YOUR_PROJECT_REF` below with the project reference from Supabase project settings. Deploy both new functions and redeploy the existing three, because their shared access checks now reject recovery sessions for Admin actions:

```powershell
npx.cmd --yes supabase@latest functions deploy admin-reset-staff-password --project-ref YOUR_PROJECT_REF --use-api --no-verify-jwt
npx.cmd --yes supabase@latest functions deploy complete-password-recovery --project-ref YOUR_PROJECT_REF --use-api --no-verify-jwt
npx.cmd --yes supabase@latest functions deploy admin-create-staff --project-ref YOUR_PROJECT_REF --use-api --no-verify-jwt
npx.cmd --yes supabase@latest functions deploy admin-set-staff-active --project-ref YOUR_PROJECT_REF --use-api --no-verify-jwt
npx.cmd --yes supabase@latest functions deploy complete-password-change --project-ref YOUR_PROJECT_REF --use-api --no-verify-jwt
```

Docker is not required for these `--use-api` deployments. Confirm all five names appear under **Edge Functions**.

Hosted Edge Functions receive `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` automatically. Only server code reads the service-role key. See [Supabase function secrets](https://supabase.com/docs/guides/functions/secrets).

`--no-verify-jwt` disables the gateway's legacy JWT check, while every handler still validates the caller with Supabase Auth `getUser`. The email function then requires an active Admin who completed password setup. The recovery function requires a verified recovery/invite session, updates only that session's user, and clears `must_change_password` only after Auth accepts the password. Sending an email never clears that flag. The function chooses the recipient from Supabase Auth and uses a fixed redirect; the app cannot supply a different email or redirect.

## 5. Android deep link setup (already included)

Android needs to know which app opens the URL. This project already includes the following inside `.MainActivity` in `android/app/src/main/AndroidManifest.xml`:

```xml
<meta-data android:name="flutter_deeplinking_enabled" android:value="false" />
<intent-filter>
    <action android:name="android.intent.action.VIEW" />
    <category android:name="android.intent.category.DEFAULT" />
    <category android:name="android.intent.category.BROWSABLE" />
    <data android:scheme="ph.edu.evsu.clearance"
        android:host="auth" android:path="/reset-password" />
</intent-filter>
```

1. Leave this filter inside the existing activity, separate from the launcher filter.
2. The **scheme** is `ph.edu.evsu.clearance`, **host** is `auth`, and **path** is `/reset-password`. Together they exactly match the Supabase redirect above.
3. Flutter's default deep link handler is disabled so `app_links` handles the callback once. Supabase's automatic URL listener is disabled for the same reason. The app handles both cold starts and links received while running, and sends them to the guarded reset screen.
4. Stop the running app and rebuild/install it; hot reload cannot apply Android manifest changes:

   ```powershell
   flutter pub get
   flutter devices
   flutter run -d DEVICE_ID
   ```

   Replace `DEVICE_ID` with the Android phone/emulator ID. If only one device is available, `flutter run` is sufficient.
5. Optionally check Android's link routing from a second PowerShell window:

   ```powershell
   adb shell am start -W -a android.intent.action.VIEW -c android.intent.category.BROWSABLE -d "ph.edu.evsu.clearance://auth/reset-password" ph.edu.evsu.evsu_clearance
   ```

   With multiple connected devices, add `-s DEVICE_ID` immediately after `adb`. If `adb` is not on PATH, use your Android SDK's `platform-tools\adb.exe` instead. This bare URL has no valid recovery credentials, so **Reset link unavailable** is the expected result. It tests app opening only. Use an actual new email link to test changing a password.

If your Android setup still says `sdkmanager not found`, install **Android SDK Command-line Tools (latest)** from Android Studio → SDK Manager → SDK Tools, then run `flutter doctor --android-licenses`. The Visual Studio desktop workload is not required for Android.

The equivalent URL scheme and disabled default Flutter handler are already included in `ios/Runner/Info.plist`. Testing iOS still requires a Mac and Xcode. See [Supabase mobile deep linking](https://supabase.com/docs/guides/auth/native-mobile-deep-linking).

## 6. Test on the phone or emulator

1. Use an existing active staff account with an email inbox you control.
2. In the app, open **Staff Login → Forgot password?**, enter the email, and tap **Send reset email**. The response deliberately does not reveal whether an account exists.
3. Open the newest email **on the same phone/emulator and same app installation that requested it**. Flutter uses PKCE, which keeps a local verifier on that device. Do not reinstall the app between requesting and opening the email.
4. Tap the email's password button. Confirm the app opens **Set new password**, without asking for the old password. Choose 12–128 characters with uppercase, lowercase, a number, and a symbol. Confirm and save.
5. Confirm you return to Staff Login. Sign in with the new password and check that your correct role home opens. The old password should no longer work.
6. Request a new email, close the app normally, and open that email to test a cold start. Request another and open it while the app is running to test a warm start. Wait at least a minute between requests, or longer if Supabase reports a rate limit.
7. As Admin, tap a staff row's **Reset password / resend invite → Send email**. Open that email on the **staff member's** phone. This server-sent link does not depend on a verifier stored on the Admin's phone.
8. Repeat step 7 with a newly created staff account that still needs password setup. After setting a password from the email, it should be able to sign in without being asked for the lost temporary password.
9. Verify an inactive account's reset button is disabled. Reactivate it first if it needs access restored.
10. Test an expired/reused link. Supabase may show an expired-link error in the browser, or redirect the error to the app. The app offers **Request a new email** when it receives an invalid callback. Always request and use the newest email instead of editing or reusing its URL.

On an emulator, open the inbox in its browser. An email opened on the PC cannot open the emulator's app. If an email app keeps the link inside its own browser, use its **Open in browser** option and accept the prompt to open EVSU Clearance.

The app must already be installed to open its custom scheme. Live email delivery and the phone's browser-to-app handoff must be checked against your configured Supabase project; local automated tests use fake email/Auth services and do not send real mail.

## Local checks

```powershell
flutter analyze
flutter test
cd supabase\functions
npx.cmd --yes deno task check
npx.cmd --yes deno task test
```

The isolated PostgreSQL test runner also checks the new migration, including recovery-session RLS restrictions and normal sign-in access. Run it only against a separate local test cluster, as described in `supabase/tests/run_schema_checks.py`.
