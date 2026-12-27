# Push and email notifications: setup guide

This phase adds staff login alerts, daily signatory reminders at **8 AM Philippine
time**, and student emails for submission, verification, every approval, rejection,
resubmission, and final completion. There is no SMS.

Firebase Cloud Messaging (FCM) sends push notifications. One shared sender uses
Resend or SMTP for application email. Follow the [email provider setup and Admin test guide](email_setup.md)
for Resend, Gmail app passwords, daily limits, and switching providers.
Your existing Supabase Auth email settings still handle invites and password
resets; configuring Resend below does not change those settings.

The code is ready locally. You must supply your project's configuration and deploy
the backend before live notifications can arrive. Use test accounts and an inbox
you control for the first test.

## 1. Create the Firebase project and connect Android

1. Open [Firebase Console](https://console.firebase.google.com/) and create a
   project for the school. Google Analytics is optional for this feature.
2. In **Project settings → General**, add an **Android app**.
3. Enter this exact Android package name: **`ph.edu.evsu.evsu_clearance`**.
   The nickname can be `EVSU Clearance Android`. SHA fingerprints are not needed
   for this email/password + FCM integration.
4. Download **`google-services.json`**. Put it at
   **`android/app/google-services.json`** in this project. Keep the exact filename.
5. The Google Services Gradle plugin is already configured in this repository.
   Do not add it a second time. No `firebase_options.dart` is needed by this
   implementation: it initializes Firebase from the native configuration files.
6. In **Project settings → Cloud Messaging**, confirm the **Firebase Cloud
   Messaging API (V1)** is enabled. If prompted, enable it in the linked Google
   Cloud project. Do not use a legacy server key.
7. Use a real Android phone with Google Play services, or an emulator image that
   includes Google Play. Allow notifications when the app asks. Android 13 and
   newer require this permission before notifications can be shown.

These are native Firebase application identifiers, not server credentials.
The setup follows [Firebase's Flutter setup](https://firebase.google.com/docs/flutter/setup)
and [FCM client requirements](https://firebase.google.com/docs/cloud-messaging/flutter/get-started).

## 2. Create the Firebase server credential

1. In Firebase, open **Project settings → Service accounts → Firebase Admin SDK**.
2. Choose **Generate new private key** and download the JSON file. This is a
   different file from `google-services.json`.
3. Keep this private file outside the app/repository. Never put it in `assets`,
   the Flutter `.env`, a screenshot, or a Git commit.
4. You will paste the full JSON contents into a **Supabase Edge Function secret**
   in step 4. It includes `project_id`, `client_email`, and `private_key`.
   Keep the JSON intact, including the escaped newlines in the private key.
5. The service account needs permission to send FCM messages in this same project.
   If using a dedicated restricted service account, grant the Firebase Cloud
   Messaging API Admin role (`roles/firebasecloudmessaging.admin`).

The worker signs an OAuth request and sends through the
[FCM HTTP v1 API](https://firebase.google.com/docs/cloud-messaging/send/v1-api).
Firebase server credentials remain in Supabase.

## 3. Set up application email with Resend

1. Create an account at [Resend](https://resend.com/).
2. Add a sending domain the school controls, such as a notification subdomain.
   Ask the person managing the school's domain to add the DNS records shown by
   Resend. Wait until Resend marks the domain verified.
3. Create an API key with permission to send email for that domain.
4. Choose a sender on the verified domain, for example
   `EVSU Clearance <clearance@YOUR-VERIFIED-DOMAIN>`.
5. For initial testing, Resend's test sender can send only to the recipients its
   test-account rules allow. Verify a domain before testing arbitrary student
   or staff addresses.

The function uses [Resend's send-email API](https://resend.com/docs/api-reference/emails/send-email),
with a stable idempotency key for retries. Emails contain plain text.

## 4. Add Supabase Edge Function secrets

Open your Supabase project → **Edge Functions → Secrets**. For Resend add these secrets:

| Name | Value |
| --- | --- |
| `FIREBASE_SERVICE_ACCOUNT_JSON` | The entire private service-account JSON from step 2 |
| `RESEND_API_KEY` | Your Resend sending API key |
| `EMAIL_PROVIDER` | `resend` (use the email guide for `smtp`) |
| `NOTIFICATION_FROM_EMAIL` | Your verified sender, such as `EVSU Clearance <clearance@YOUR-VERIFIED-DOMAIN>` |
| `NOTIFICATION_WORKER_SECRET` | A new random secret used only by the notification scheduler |

To generate the last secret in PowerShell, run:

```powershell
$notificationSecret = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')
Set-Clipboard -Value $notificationSecret
```

Paste the clipboard into `NOTIFICATION_WORKER_SECRET`. Keep the same value for
Vault in step 7. Do not substitute your public Supabase key here.

Supabase supplies `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, and
`SUPABASE_ANON_KEY` to deployed functions. Do not place the service-role key or
any of the four secrets above in the Flutter `.env`. The app's `.env` still holds
only the Supabase URL and public client key.

## 5. Apply the database migration

First confirm the project's migrations **001 through 009** have already been
applied. This migration builds on those phases.

1. Open **Supabase → SQL Editor → New query**.
2. Open `supabase/migrations/202611010010_notifications.sql` locally.
3. Copy the **whole file** into SQL Editor and run it once as the project owner.

This adds device registrations and the reliable delivery queue, captures new
Auth sessions for login alerts, and captures saved clearance actions for student
updates. It does not send messages or enable scheduled jobs yet.

Do not rerun the migration manually after it succeeds. If you normally use CLI
migrations with this project's migration history already synchronized, use
`npx.cmd supabase db push` instead of pasting the same migration again.

## 6. Deploy the two Edge Functions

Open PowerShell in `C:\Users\jetve\Downloads\evsu-clearance`. Node.js must be
installed for `npx.cmd`. The project reference is in Supabase's project settings
and dashboard URL; it is not a secret.

```powershell
npx.cmd supabase login
npx.cmd supabase link --project-ref YOUR_PROJECT_REF
npx.cmd supabase functions deploy login-alert --no-verify-jwt
npx.cmd supabase functions deploy send-notifications --no-verify-jwt
```

Replace `YOUR_PROJECT_REF` with your project reference. The `--no-verify-jwt`
flag is intentional: these server-only workers validate the dedicated worker
secret themselves. They reject public keys and ordinary staff JWTs. They cannot
be used to choose arbitrary recipients or message text.

`login-alert` sends queued staff sign-in alerts. `send-notifications` sends
student updates and daily reminders. No public login-alert API call from the
phone is needed; the database detects sign-ins even outside the app.

## 7. Connect Supabase Vault and enable the schedule

Vault holds secrets for database jobs. It is separate from Edge Function Secrets;
the worker secret must have the **same value in both places**.

1. Open **Database → Vault** in your Supabase project. Enable Vault if prompted.
2. Add a secret named **`notification_project_url`**. Its value is your project
   URL: `https://YOUR_PROJECT_REF.supabase.co` (no `/functions/v1` suffix).
3. Add a secret named **`notification_worker_secret`**. Paste the exact same random
   value used for `NOTIFICATION_WORKER_SECRET` above.
4. Open `supabase/setup/notification_cron.sql` locally. Copy the entire file into
   a new SQL Editor query and run it as project owner. It enables `pg_cron` and
   `pg_net`, and creates three named jobs. This setup file can be rerun safely.
5. In **Integrations → Cron**, or the SQL query below, confirm the jobs are active.

```sql
select jobname, schedule, active
from cron.job
where jobname like 'clearance-%'
order by jobname;
```

Expected jobs:

| Job | Schedule | Purpose |
| --- | --- | --- |
| `clearance-login-alerts` | Every minute | Send login alerts |
| `clearance-notification-delivery` | Every minute | Send student updates and reminders |
| `clearance-daily-reminders` | `0 0 * * *` UTC | Queue reminders at 8 AM Philippine time |

Daily reminders include only active signatories with completed password setup,
whose saved position and department match a verified request's current pending
step. Earlier steps must all be approved. Repeating the daily job on the same
Philippine calendar date does not create duplicate deliveries for that recipient.
Delivery rechecks that the staff member still has actionable requests. Old daily
reminders expire at the next Philippine calendar day rather than accumulating.

Scheduling uses the [Supabase Cron, pg_net, and Vault approach](https://supabase.com/docs/guides/functions/schedule-functions).
Times above assume the hosted database's standard UTC cron configuration.

## 8. Build and test Android

After the Firebase file is in place, run:

```powershell
flutter pub get
flutter analyze
flutter test
flutter devices
flutter run -d YOUR_DEVICE_ID
```

Replace `YOUR_DEVICE_ID` with the phone or emulator ID shown by `flutter devices`.
Fully rebuild/restart after adding Firebase files; hot reload is insufficient.

1. **Login:** sign in with a test staff account and allow notifications. Within
   about one minute, check its email inbox and phone. Put the app in the background
   to see an OS notification; while open, the app shows a floating snackbar.
2. **No duplicate on restore:** close/reopen the app while still signed in.
   Restoring the session or refreshing its access token must not create a new
   login alert. A new sign-in, including a recovery/invite Auth session, does.
   First-password verification also creates an Auth session on the server.
3. **Student:** submit a test request with an inbox you control and allow push.
   Have the Registrar verify it; then approve the signatory steps and confirm as
   Registrar. Use a separate test request to check rejection. Each saved change
   queues an email and a push. Completion has its own message. Resubmission
   notifications are covered by the database tests using the existing
   `resubmit_clearance_request` function; this phase adds no resubmission screen.
4. **Open notification:** tap a student notification. Check Status must still
   ask for Student ID + birthdate. A staff notification uses the normal login
   and role checks; it grants no extra access.
5. **Daily reminder:** leave a verified request at a signatory's turn, then run
   `select clearance_private.queue_daily_reminders();` in SQL Editor. Wait for
   the next minute. Only current signatories should receive reminders. Running
   this again today does not resend already queued messages.
6. **Permission denied:** deny notification permission on another test install.
   Sign-in/submission must work and email must still arrive. Enable notifications
   in the phone's Settings, reopen the app, and sign in or check student status
   again to register push.
7. **Sign out/shared device:** log out, then log in as another test staff member.
   The token belongs to the new session. Revoked sessions and deactivated staff
   must not receive new queued pushes for the old account.

Student credentials for token refresh are kept only in memory. After restarting
the app or reinstalling, use Check Status again to associate the current token.
The existing request model stores one current student device token per request;
the latest successful registration replaces the previous student device. Staff
can register several active devices. Notifications already delivered to a phone
cannot be recalled by signing out.
The request form explains email and device-token use in its privacy notice;
new submissions record notice version `student-v2`.

## 9. iPhone setup (requires a Mac)

The project now targets **iOS 15 or newer**, as required by the Firebase SDK used
here. Windows cannot build or sign the iPhone app.

1. In the same Firebase project, add an iOS app with bundle ID
   **`ph.edu.evsu.evsuClearance`**.
2. Download `GoogleService-Info.plist`. In Xcode, add it to the **Runner** target
   at `ios/Runner/GoogleService-Info.plist`, with **Copy items if needed** and
   **Runner target membership** selected.
3. In Runner's **Signing & Capabilities**, select the school's Apple team and add
   **Push Notifications** and **Background Modes → Remote notifications**.
   Let Xcode create the matching entitlements and provisioning profile.
4. Create an APNs authentication key in the Apple Developer account. In Firebase
   **Project settings → Cloud Messaging → Apple app configuration**, upload the
   `.p8` key and enter its Key ID and Apple Team ID. Keep the key outside this repo.
5. Leave Firebase method swizzling enabled (do not set
   `FirebaseAppDelegateProxyEnabled` to `NO`).
6. On the Mac, run `flutter pub get`, then build/run on a signed iPhone and allow
   notification permission. If the APNs token was not ready at the first attempt,
   return to the app and check status/sign in again to retry registration.

These Apple requirements are documented in [Firebase's FCM Flutter client guide](https://firebase.google.com/docs/cloud-messaging/flutter/get-started).

## Troubleshooting and delivery checks

Use SQL Editor as project owner to see delivery outcomes without printing private
addresses or push tokens:

```sql
select id, notification_type, channel, status, attempt_count,
       last_error, created_at, sent_at
from public.notification_log
order by created_at desc
limit 50;
```

- **No login rows:** confirm migration 010 ran, then do a new sign-in. Session
  restoration is deliberately not a new login.
- **Queued rows never change:** verify cron jobs, Vault names, and both deployed
  functions. In Edge Function logs, `401` means the two worker secrets differ.
- **`missing_...`:** add the named Edge Function secret.
- **`email_http_403`:** verify sender domain/API-key permissions and Resend test
  recipient restrictions. Check spam folders and Resend's dashboard too.
- **`google_oauth_...` / `push_http_403`:** verify the service-account JSON, IAM
  permissions, and that FCM V1 is enabled in the same Firebase project as the app.
- **`push_unregistered`:** the phone token is no longer valid. The worker removes
  it; reopen the app and sign in/check status to register the current token.
- **No push row:** no token was registered when the event occurred. Email still
  queues. Check permission, native Firebase configuration, and APNs setup on iOS.
- **Cron says succeeded but no delivery:** that only confirms the SQL job ran;
  inspect the Edge Function logs and `notification_log` for delivery results.

Email and each device push are separate queue rows, so failure in one does not
prevent another. Workers claim at most ten rows per invocation and retry temporary
failures up to six attempts, with increasing delays. Larger queues take longer
than one minute. Failed rows stay visible for diagnosis. `sent` means the provider
accepted the message, not that the person opened it or the OS displayed it.

After fixing a provider configuration problem, retry a specific recent failed
delivery in SQL Editor (replace the UUID):

```sql
update public.notification_log
set status = 'queued', attempt_count = 0, available_at = now(),
    lease_id = null, lease_until = null, last_error = null
where id = 'PASTE-FAILED-NOTIFICATION-UUID' and status = 'failed';
```

Do not repeatedly replay old events: Resend's idempotency window is finite, and
FCM has no exactly-once delivery guarantee. A crash after a provider accepts a
message but before the database records success can cause a duplicate push.
Use Check Status as the authoritative record of clearance progress.

To pause delivery, run:

```sql
select cron.alter_job(jobid, active := false)
from cron.job where jobname in (
  'clearance-login-alerts', 'clearance-notification-delivery', 'clearance-daily-reminders'
);
```

Use `active := true` to resume. Saved clearance actions continue to queue updates
while delivery is paused. Monitor the private log and agree a retention policy
with the school before removing old records.

## Automated checks for developers

```powershell
flutter analyze
flutter test
npx.cmd --yes deno task --config supabase/functions/deno.json check
npx.cmd --yes deno test --allow-env --config supabase/functions/deno.json supabase/functions/tests/
python -u supabase/tests/run_schema_checks.py --port YOUR_ISOLATED_POSTGRES_PORT
```

The Python harness requires a running isolated local PostgreSQL cluster. It
creates and removes its own temporary test database. Never point it at production.
These checks use fake email/FCM transports and an Auth-session table stub; the
phone steps above still need to be completed against your configured Supabase,
Firebase, Resend, and (for iOS) Apple accounts.

## Student email update rollout (migration 017)

Pause the `clearance-notification-delivery` cron job during this rollout, then
resume it after deployment so the old worker cannot send the new confirmation.

1. In Supabase SQL Editor, run the complete contents of
   `supabase/migrations/202611130017_student_email_updates.sql` after migrations
   001-016. This adds email-only event snapshots to the existing private queue.
2. Deploy the workers from this project folder:
   ```powershell
   npx.cmd supabase functions deploy send-notifications --no-verify-jwt
   npx.cmd supabase functions deploy login-alert --no-verify-jwt
   ```
3. Keep the existing Resend secrets and cron schedule. No Flutter rebuild is needed.

Using a test inbox you control, submit a new clearance, verify it, approve each
configured signatory step, then confirm it. Expect one email per action. The last
signatory's single email says both "step n of m" and "All signatories approved,"
with Registrar final confirmation as the next step. Also reject a separate test
request and resubmit it; its emails must omit the rejection remarks.

Check the HTML version (maroon and cream) and the plain-text alternative in your
mail client's message source. Both must show the reference, status, next step,
and the exact required footer. No actual Student ID, birthdate, student email,
student/staff names, rejection remarks, app links, or buttons appear in the
subject/body. The recipient address necessarily remains in the delivery envelope.
Plain text has the same content; plain-text email cannot display colors.

Wait for another cron run after delivery: the sent event must not be sent again.
Check the private notification log using the query above. Event keys, row IDs,
leases and provider idempotency keys are preserved; push content and triggers
remain as before. The submission confirmation adds email only. Existing queued
student emails are upgraded, and historical submissions are not resent. As with
the existing worker, do not manually replay old deliveries beyond the provider's
idempotency window.

Automated targeted checks (no real emails are sent):
```powershell
npx.cmd --yes deno test --allow-env --config supabase/functions/deno.json supabase/functions/tests/notifications_test.ts supabase/functions/tests/student_email_test.ts
```
