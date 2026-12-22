# Student email verification and reference lookup

VS Code uses the official Deno extension for `supabase/functions`. Install the
recommended `denoland.vscode-deno` extension if prompted. If `flutter clean`
removes the local editor runtime, restore it with
`powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tool\setup_deno_editor.ps1`,
then run **Developer: Reload Window** from the VS Code command palette.

Apply `supabase/migrations/202612200019_student_email_identity.sql` once, after migration 018.
This is the only migration for this change. Existing reference numbers continue to work.
Old birthdates remain stored but new requests omit them. Update the app and functions
together because the old public submission and Student ID/birthdate RPCs are removed.

## Configure secrets

Keep the shared email provider secrets from [email setup](email_setup.md).
In Supabase **Edge Functions > Secrets**, add `STUDENT_VERIFICATION_SECRET` with a
random value of at least 32 characters. Generate one locally in PowerShell and paste
the result directly into the dashboard. Do not put it in Flutter or Git.

```powershell
$studentSecretBytes = New-Object byte[] 32
$studentSecretGenerator = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$studentSecretGenerator.GetBytes($studentSecretBytes)
[Convert]::ToBase64String($studentSecretBytes)
$studentSecretGenerator.Dispose()
```

Set `ALLOWED_WEB_ORIGINS` to your actual site origins separated by commas, including
`http://localhost:7357` for local Chrome tests. Exact schemes and ports must match.
Changing the verification secret invalidates outstanding codes/tokens and resets
the hashed IP/device associations. Keep it stable during normal operation.

## Apply and deploy

Open the migration file, copy the entire contents into Supabase SQL Editor, and Run.
Do not rerun it. Alternatively use `npx.cmd --yes supabase@2 db push` only when your
CLI migration history already matches the project. Do not use both methods.

From the project folder, after CLI login and linking to your project, run

```powershell
npx.cmd --yes supabase@2 functions deploy student-send-otp
npx.cmd --yes supabase@2 functions deploy student-verify-otp
npx.cmd --yes supabase@2 functions deploy student-submit-request
npx.cmd --yes supabase@2 functions deploy student-check-status
npx.cmd --yes supabase@2 functions deploy student-find-references
npx.cmd --yes supabase@2 functions deploy send-notifications
npx.cmd --yes supabase@2 functions deploy login-alert
flutter run -d chrome --web-port=7357 --dart-define-from-file=env/web.json
```

Use the configured public-only `env/web.json` described in the README. Stop any
older Flutter run before using this command: browser refresh and hot reload do
not add missing compile-time settings to an already running build. A run without
these settings opens the screens but cannot contact Supabase.

The public functions do not require a student account. CORS allows only configured
browser origins. SQL RPCs are service-role only. The verification table has RLS
and no client grants or policies, including for signed-in Admin users.

## Policy settings

The `app_settings` table defaults to `student_email_policy = "any_verified"` and
`allowed_student_email_domains = ["evsu.edu.ph"]`. Values are JSON. An active Admin
with completed password setup can read/update settings through RLS. This change
does not add a new Admin Setup screen.

To restrict new verification/submission to configured EVSU domains, run

```sql
update public.app_settings set value = '"evsu_only"', updated_at = now()
where key = 'student_email_policy';
```

Use `"any_verified"` to allow personal addresses again. The configurable
`blocked_student_email_domains` list blocks listed disposable domains and their
subdomains. The seeded list is deliberately small and should be maintained as new
disposable providers appear. Recovery uses the same policy when requesting a code.

## Test checklist

1. Submit with a personal email under `any_verified`. Whitespace and uppercase are
   normalized. No birthdate field should appear. Submission requires email verification.
2. Confirm the six-digit code arrives through Gmail SMTP or Resend. A second send
   within 60 seconds fails. More than three sends to one email per hour or ten from
   one IP per hour fail, including parallel calls. Failed provider deliveries still
   consume the reservation to prevent repeated sends after uncertain delivery.
3. Enter five wrong codes. Even the correct code must then fail. Codes expire after
   ten minutes. Resending invalidates the earlier unverified code for that purpose.
4. Submit with the verified token. The stored email must match the verified address
   even if a caller adds a different email to the request JSON. Reuse and tokens
   older than 30 minutes must fail. A failed transaction leaves the token usable.
5. Confirm the receipt and email contain `EVSU-XXXX-XXXX-XXXX`, with no 0/O/1/I in
   the random part. Copy it, then look it up using lowercase. Old references work too.
6. Try five incorrect references. Further lookups from that IP or device fail for
   the rolling 15-minute window, including correct references. All lookup failures
   show the same message. Browser refresh retains the random device identifier.
7. Choose **Find my reference number**, verify the email, then email the references.
   The list is sent only to the verified address. It is never returned to the browser.
   Recovery tokens cannot submit requests, and submission tokens cannot recover references.
8. Switch to `evsu_only`. Personal addresses receive a clear policy message. Try a
   listed disposable domain under either policy and confirm it is rejected.
9. Resubmit a rejected request after verifying its existing email. Its reference and
   earlier approvals stay unchanged. A different verified email cannot resubmit it.
10. Test direct anonymous and staff reads of the verification table and direct calls
    to the new SQL RPCs. They must be denied. Staff notification push is unchanged.

## Operational details

Only hashes of codes, tokens, and client IPs are stored. Plain codes are held in
memory only long enough to send. No full message bodies, tokens, or secrets are logged.
Email ownership is not school identity verification. The Registrar still checks records.

IP limits use `CF-Connecting-IP` from the hosted ingress and fail closed when it is
missing. Verify this header is supplied and overwritten by your deployment's trusted
proxy before public rollout. Self-hosted origins must be reachable only through that
proxy. Client-provided JSON IPs and the first X-Forwarded-For entry are ignored.
Device identifiers supplement IP limits and can be reset by clearing browser storage.

Recovery mail is sent immediately. If delivery fails after consuming its token,
request another code to retry. SMTP uncertain delivery can still cause duplicate
mail as described in the shared email guide. The verification and access-event
tables should be periodically purged of rows older than your retention window,
always keeping at least the last hour for rate limits.

Automated checks run locally and do not send real emails. Live provider delivery,
hosted proxy headers, and browser CORS need the deployment checks above.
