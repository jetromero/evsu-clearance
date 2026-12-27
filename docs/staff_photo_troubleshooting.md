# Staff photo fix (staging)

## What failed

The live staging site's CSP allowed `blob:` images but omitted `blob:` from
`connect-src`. The installed `image_picker_for_web` returns a local blob URL;
`cross_file` reads it with XMLHttpRequest when the app calls `length()` or
`readAsBytes()`. Chrome blocked this read **before upload**, returning status 0
and a `connect-src` violation. This is not limited to Messenger.

The same Chrome probe against the corrected policy returns 200 with the expected
bytes and no CSP violation. `tool/prepare_web_hosting.py` now adds only `blob:` to
`connect-src`. It does not add remote hosts, wildcards, public Storage access or
relax any role/ownership policy.

The existing crop flow already uses bytes on web and Android, supports web, strips
metadata, and produces a 512 x 512 JPEG smaller than 300KB. No `dart:io`, local file
path upload or native crop plugin was introduced. Web skips Android lost-data
recovery. File chooser cancellation remains a cancellation, not an upload error.

Errors now show:

> We couldn't upload your photo. Please try again, or open this page in Chrome or Safari.

The new diagnostic RPC records the failing step, exception category, safe reason,
SDK error code and HTTP status **when the SDK provides one**. SQLSTATE is not an
HTTP status; missing statuses remain null. Debug builds also print these safe
fields. Raw messages, filenames, emails, photo bytes and signed URLs are excluded.
Avatar decoding errors were previously swallowed; they are now diagnosed too,
with the initials/logo fallback retained.

## What was and was not checked live

- Confirmed the deployed CSP failure in isolated Chrome without logging in.
- Storage preflight succeeds (200). Storage handles its own CORS; the Edge
  Function origin secret does not govern this photo path.
- Anonymous profile/photo RPC probes return 401 / 42501, as they should.
  These responses do not prove the bucket or every policy is correctly installed.
- The new diagnostic RPC is not deployed yet (404 / PGRST202).
- `admin-create-staff` preflight from staging returns 403 without an allowed-origin
  header. Add the staging origin below for those separate staff services.
- No authenticated staging account was available for a real upload/signed-URL
  round trip. The bucket/policies require the SQL check below. A physical
  Messenger WebView and Android app still need the acceptance checks below.

## Apply in order

Use **only the TEST Supabase project `lkfukjomwjdanasnretx`**, which is the project
in `env/web.staging.json`. Do not run these against the future production project.

1. In that project's SQL Editor, paste and run
   `supabase/setup/diagnose_staff_photos.sql`. Expect:
   - `profiles.photo_path` and `prompted_for_photo`.
   - Private `staff-photos` bucket, limit 307199 bytes, MIME `image/jpeg`.
   - Three permissive read/insert/delete policies from migration 016 and four
     restrictive guards from migration 030.
   - `set_own_profile_photo`, `clear_profile_photo`, `claim_profile_photo_prompt`.
   Missing prerequisites must be installed from the repository's migrations in
   order, starting with `202611120016_profile_photos.sql` if not applied, through
   `202612260030_audit_security.sql`. Do not rerun applied migrations or add a
   public-read policy. Migration history can be absent if SQL was pasted manually;
   check the actual objects, not only the history.
2. Paste and run the entire new
   `supabase/migrations/202612270035_staff_photo_diagnostics.sql` **once**.
   It adds the diagnostics only; it does not change photo Storage policies.
   Only active, fully set-up Admins can read the table. Active staff can report
   through a narrow RPC, capped at 20/minute and 100/day per account. Anonymous,
   inactive and recovery sessions cannot report. Reports expire after 14 days.
3. Set these TEST-project Edge Function secrets (these values are public origins,
   not credentials). Keep any other legitimate TEST site origins in the first
   comma-separated value if you use them. Do not add the production site here.

   ```powershell
   npx.cmd supabase secrets set --project-ref lkfukjomwjdanasnretx "ALLOWED_WEB_ORIGINS=https://evsu-clearance-staging.evsu-clearance.workers.dev" "DEVELOPMENT_WEB_ORIGINS=http://localhost:7357"
   ```

   No new photo Edge Function, email secret or Edge Function deployment is needed:
   photos use authenticated Storage and database RPCs. Existing functions read
   these origin secrets at runtime. No trailing slashes or paths in origins.
4. The local Android build restored `android/key.properties`, which the web
   secret scan correctly blocks. From the repository folder, preserve it in a
   new private backup folder (this does not move/delete your keystore):

   ```powershell
   if (Test-Path -LiteralPath '.\android\key.properties') {
     $photoDeployBackup = Join-Path $env:USERPROFILE ('evsu-clearance-private\photo-deploy-' + [guid]::NewGuid().ToString('N'))
     New-Item -ItemType Directory -Path $photoDeployBackup | Out-Null
     Move-Item -LiteralPath '.\android\key.properties' -Destination (Join-Path $photoDeployBackup 'key.properties')
     Write-Host "Signing settings preserved in $photoDeployBackup"
   }
   ```

   Restore that file to `android/key.properties` before the next Android release.
   Then deploy the corrected web build:

   ```powershell
   .\scripts\deploy-web.ps1 -Env staging
   ```

   The script reruns analysis, builds, scans and deploys. Never bypass the secret
   scan or delete your keystore. The corrected CSP is generated by this
   deployment script; copying
   only `main.dart.js` will not fix the hosting headers.
5. Close the old browser tab and reopen:
   `https://evsu-clearance-staging.evsu-clearance.workers.dev/profile`.
   Sign in normally if redirected. On laptop Chrome, a hard reload also works.

## Read the private diagnostics

After a failure, run in the TEST SQL Editor (or query as an authenticated Admin):

```sql
select occurred_at, actor_id, stage, exception_type, reason, http_status, error_code
from public.staff_photo_diagnostics
order by occurred_at desc
limit 50;
```

`read_bytes / local_blob_read_failed` means local blob access; `upload` with a
403/policy reason means Storage authorization; `save_path / PGRST202` points to a
missing RPC/schema cache; `signed_url` or `image_load` isolates avatar loading.
An offline device cannot send a report until connectivity returns; reporting is
best effort and does not delay retry. SQL Editor uses a privileged database role;
ordinary app users remain governed by RLS. These client reports are diagnostic
hints, not trusted approval/audit events.

## Test on laptop Chrome and phone Chrome

1. Sign in as an active test staff member who finished password setup. Open
   Profile > Change photo, pick a JPG or PNG, adjust the square, tap Use photo.
2. Check the profile and header avatars update. Navigate away/back, refresh, and
   sign out/in; the chosen photo should persist. Wait over five minutes and
   navigate again to exercise signed-URL renewal.
3. Replace it with a different photo; check the new image appears. Cancel the
   picker and crop dialog separately: the existing photo must stay unchanged.
4. On laptop DevTools > Network, the successful sequence is Storage POST upload,
   `set_own_profile_photo` RPC, profile reload, signed-URL creation, image GET.
   All should be successful. The uploaded payload is JPEG, 512 x 512, under
   307200 bytes. Do not share a HAR or screenshot containing signed links/tokens.
5. Disconnect before Use photo. Confirm the generic browser suggestion appears,
   reconnect, retry successfully, and ensure the button cannot double-upload
   while busy. Test an invalid image too.
6. Repeat from Messenger's in-app browser. If that WebView refuses to open the
   system picker, use its menu > Open in browser and repeat in Chrome/Safari.
   A host app can suppress its picker without returning an error; the web page
   cannot override that OS/browser restriction.
7. Remove the photo, confirm the prompt and check initials/Admin logo return.
   Check a second staff account cannot overwrite the first account's file, and
   unsigned visitors cannot read photos or the diagnostic table. Student screens
   must never display staff photos.
8. If testing the Android app, rebuild/install the APK using the existing signed
   release guide and repeat steps 1–3 and 7. Web-only CSP changes need no APK
   update; the improved messages/diagnostics do.

## Local verification commands

```powershell
flutter analyze
flutter test test/profile_photo_test.dart test/photo_diagnostics_test.dart test/profile_photo_repository_test.dart
flutter test --platform chrome test/web_platform_test.dart --plain-name "Browser photo selection"
python -m unittest discover -s tool -p test_web_hosting.py
```

Diagnostic RLS/rate-limit tests also run in the existing disposable local
PostgreSQL harness (`--diagnostics-only`); they do not connect to staging.
