# Staff account recovery and email changes

## What was found and changed

The old Pages hostname came from the previous `docs/web_hosting.md` setup recipe.
The app also built self-service resets from the current browser origin, while
Admin resets used a separate `STAFF_PASSWORD_RESET_REDIRECT` secret with a native
fallback. These independent destinations could disagree with Auth's Site URL and
redirect allowlist. The old same-browser PKCE instructions are removed.

There was no Change email row action or account email update Edge Function.

The hosted configuration was **not inspected or changed**: the Supabase CLI on
this computer reported “Access token not provided”. Secret values are not returned
by the secret-list API. The reported 522 URL therefore identifies a stale email
destination, but does not prove which hosted setting originally supplied it.
The steps below replace all four possible sources: build configuration, Edge
secrets, Auth URLs and templates. Previously delivered emails cannot be repaired;
request a fresh email after deployment.

Each environment now has ONE public site setting:

```json
{
  "SUPABASE_URL": "https://YOUR_PROJECT.supabase.co",
  "SUPABASE_ANON_KEY": "YOUR_PUBLIC_ANON_OR_PUBLISHABLE_KEY",
  "PUBLIC_SITE_URL": "https://evsu-clearance-staging.evsu-clearance.workers.dev"
}
```

Keep staging in `env/web.staging.json`. Production uses
`env/web.production.json`, a separate Supabase project, and its own verified
public origin. Production is not configured yet; replace its placeholders before
using it. The URL has no trailing slash, path, query or fragment. No service key
belongs in either file. `scripts/configure-staff-auth.ps1` copies the same site
setting to Supabase; no reset-specific URL secret or browser-origin fallback is used.

## Deploy to staging (PowerShell in the project folder)

Do this during a short testing pause: old reset links stop working with the new
app, and the app requires the new functions. Apply the migration before deploying
functions. Node/Flutter and Cloudflare login requirements remain in
`docs/cloudflare_deployment.md`.

```powershell
npx.cmd supabase login
npx.cmd supabase link --project-ref lkfukjomwjdanasnretx
npx.cmd supabase migration list --linked
npx.cmd supabase db push --linked --dry-run
```

Check that the earlier migrations through `202612270035` are already present.
The new SQL is the complete file
`supabase/migrations/202612300036_staff_account_recovery.sql`. Apply it ONCE:

```powershell
npx.cmd supabase db push --linked
```

If this project was maintained through SQL Editor and has no matching migration
history, paste **only that new SQL file** into the staging project's SQL Editor
instead. Do not rerun the initial schema. After applying the file manually, mark
only that migration applied:

```powershell
npx.cmd supabase migration repair 202612300036 --status applied --linked
```

Deploy all Edge Functions, because shared session validation changed and the
notification worker must permit delivery to an old email address:

```powershell
npx.cmd supabase functions deploy --project-ref lkfukjomwjdanasnretx
.\scripts\configure-staff-auth.ps1 -Env staging
.\scripts\deploy-web.ps1 -Env staging -DryRun
.\scripts\deploy-web.ps1 -Env staging
.\scripts\configure-staff-auth.ps1 -Env staging -Apply
```

Without `-Apply`, the configuration script previews public settings only. With
`-Apply`, it asks for a **Supabase personal access token** in a hidden prompt (or
uses `SUPABASE_ACCESS_TOKEN` from the current terminal), synchronizes URLs,
the two checked-in templates, 600-second expiry and six-digit length, sets the
public URL/CORS secrets, removes the legacy redirect secret, and reads back the
Auth settings to verify them. It does not print/store the token or change SMTP
credentials. The personal access token is from the Supabase account settings,
not the project's anon or service-role key.

The existing `STUDENT_VERIFICATION_SECRET` is reused only to protect rate-limit
keys. It must already contain at least 32 characters; **do not rotate it** as part
of this fix. Auth reset/invite emails use Supabase Auth SMTP. The old-address
notice uses the existing shared email provider and `send-notifications` outbox
worker. Keep that worker's existing cron/Vault configuration enabled.

## Exact Supabase values (manual alternative)

For the **staging project only**, Authentication > URL Configuration:

| Setting | Value |
|---|---|
| Site URL | `https://evsu-clearance-staging.evsu-clearance.workers.dev` |
| Redirect URL | `https://evsu-clearance-staging.evsu-clearance.workers.dev/auth/reset-password` |
| Development redirect | `http://localhost:7357/auth/reset-password` |
| Existing Android callback | `ph.edu.evsu.clearance://auth/reset-password` |

Remove the obsolete Pages address and broad wildcards from the allowlist.
Authentication > Email provider: **Email OTP Expiration = 600 seconds** and
**Email OTP Length = 6**. The expiry applies to Auth email links as well as codes;
student verification and staff approval PIN functions keep their existing rules.
The configuration script can set OTP length if the dashboard does not expose it.

Edge Function secrets (read the public URL from the environment file):

```powershell
$site = (Get-Content -Raw env/web.staging.json | ConvertFrom-Json).PUBLIC_SITE_URL
npx.cmd supabase secrets set "PUBLIC_SITE_URL=$site" "ALLOWED_WEB_ORIGINS=$site" "DEVELOPMENT_WEB_ORIGINS=http://localhost:7357" --project-ref lkfukjomwjdanasnretx
npx.cmd supabase secrets unset STAFF_PASSWORD_RESET_REDIRECT --project-ref lkfukjomwjdanasnretx
```

For production, use its own JSON, project ref and public origin. Omit localhost
from its Auth allowlist and leave `DEVELOPMENT_WEB_ORIGINS` empty. Never put the
production origin into staging's project, or staging's origin into production.

## Exact email templates to paste

Authentication > Email Templates > **Reset Password**. Subject:
`Reset your EVSU Clearance password`. Replace the body with the entire contents
of `supabase/templates/recovery.html`:

```html
<h2>Reset your EVSU Clearance password</h2>
<p>Use the link below to choose a new password. You can open it on any browser or device.</p>
<p><a href="{{ .SiteURL }}/auth/reset-password?token_hash={{ .TokenHash }}&amp;type=recovery">Set a new password</a></p>
<p>Or open <a href="{{ .SiteURL }}/auth/forgot-password">Forgot password</a>, enter this email address, choose “I have an email code”, and enter:</p>
<p><strong>{{ .Token }}</strong></p>
<p>The link and code expire in 10 minutes. Using either one makes both unavailable for reuse. Request a new email if yours has expired.</p>
<p>If you did not request this, you can ignore this email. Your password stays unchanged.</p>
```

Authentication > Email Templates > **Invite user**. Subject:
`Your EVSU Clearance staff invitation`. Replace the body with the entire contents
of `supabase/templates/invite.html`:

```html
<h2>You are invited to EVSU Clearance</h2>
<p>Your school Admin invited you to use a staff account. Choose your password using the link below. You can open it on any browser or device.</p>
<p><a href="{{ .SiteURL }}/auth/reset-password?token_hash={{ .TokenHash }}&amp;type=invite">Set up your password</a></p>
<p>Or open <a href="{{ .SiteURL }}/auth/forgot-password">Forgot password</a>, enter this email address, choose “I have an email code”, select “This code is from an invitation email”, and enter:</p>
<p><strong>{{ .Token }}</strong></p>
<p>The link and code expire in 10 minutes. Using either one makes both unavailable for reuse. Ask your Admin for a new email if yours has expired.</p>
<p>If you did not expect this invitation, contact your school Admin.</p>
```

Do not use `{{ .ConfirmationURL }}`, a hardcoded hostname, or a PKCE `code` link
in these templates. Supabase's [template variables](https://supabase.com/docs/guides/auth/auth-email-templates)
support `TokenHash`, `Token` and `SiteURL`. The server uses
[verifyOtp](https://supabase.com/docs/reference/javascript/auth-verifyotp)
with the email's type (`recovery` or `invite`). No local verifier is required.
The existing account-creation flow still gives the Admin a temporary password;
the row's reset/resend action still sends recovery mail for existing accounts.
An Auth invitation still requires a matching staff profile before staff access.

## Email-change and diagnostics behavior

Admin > Staff > row actions > **Change email** requires a confirmation. It trims
and lowercases the address, checks allowed staff domains and existing addresses,
then calls the service-role Auth API. A database trigger commits Auth/profile
changes, the named Admin audit entry and the old-address email queue together.
If any part fails, the Auth email change rolls back. Staff cannot use the Auth
API to change their own email, and Admins cannot change their own email here.

Existing sessions lose server access immediately; refresh sessions are deleted.
The open app checks access every 30 seconds and on resume. A new sign-in uses
the new email and existing password. Outstanding old recovery/invite tokens are
cleared. The account's role, active state, position, history and password stay as
they were. Queued security mail retries through the existing email worker.

Server failures are in `public.staff_account_diagnostics`: operation, stage,
actual upstream error code, exception type, status and time. Only an active,
fully set-up Admin can read it through the application API. Anonymous users,
staff and Registrars cannot read it; clients cannot write it. It does not store
passwords, OTPs, token hashes, email addresses or raw provider messages. Rows are
kept for 90 days. The project owner can inspect it in Supabase SQL Editor:

```sql
select created_at, operation, stage, error_code, exception_type, http_status
from public.staff_account_diagnostics
order by created_at desc
limit 50;

select created_at, actor_name, operation, before_value, after_value
from public.setup_audit_log
where operation = 'CHANGE_EMAIL'
order by created_at desc
limit 20;

select created_at, status, attempt_count, last_error, sent_at
from public.notification_log
where notification_type = 'staff_email_changed'
order by created_at desc
limit 20;
```

SQL Editor uses project-owner privileges; RLS restrictions apply to app users.
For Auth's generic `unexpected_failure`, inspect Supabase Auth server logs at the
same time for the provider/database detail; secret-bearing upstream messages are
intentionally not copied into the application's diagnostic table.

## What to test on staging

1. Request a reset inside Messenger. Open the newest email in Chrome, another
   browser profile, and a different device (use a fresh email for each test).
   Every link must start with the staging origin and contain `token_hash` and
   `type=recovery`. Set a password, then sign in again with it.
2. On a fresh browser, open Forgot password > **I have an email code**. Enter
   the email and six digits, without requesting mail from that browser. It must
   open password setup. A bad code gives a helpful error. The sixth failed
   verification for an email within 15 minutes is rate-limited.
3. Request a new reset; use its link once, then reopen it in a fresh/private
   browser. Repeat after waiting more than 10 minutes. Expect **“This link has
   expired. Request a new one.”** A code cannot be reused after its link was used.
4. Test an invitation for a disposable test staff identity with a provisioned
   profile. Test the link in another browser. With a fresh invitation, test the
   six-digit backup and tick **This code is from an invitation email**.
5. As Admin, change an active test staff email with mixed case and spaces. Check
   Auth > Users and `profiles.email`: both show the normalized new address.
   Confirm the old inbox receives the notice and the audit names the Admin.
   Keep an old staff browser open: actions fail immediately, and it signs out
   within 30 seconds/on resume. The new email signs in with the same password.
6. Try an already-used address, a disallowed domain, a malformed address, Cancel,
   and leaving edited input. No partial changes. Try an inactive account: it
   stays inactive and the old address still receives its security notice.
7. Confirm Registrar/Signatory accounts have no Change email action and cannot
   invoke the Admin function directly. Confirm they cannot read diagnostics.
8. Check normal staff login, first-password setup, Admin reset/resend, signatory
   queues, approvals, logout, browser refresh/back, and notification delivery.

Local checks:

```powershell
flutter analyze
flutter test test/password_recovery_test.dart test/staff_admin_screens_test.dart test/auth_access_test.dart test/public_site_test.dart test/public_supabase_settings_test.dart
flutter test test/web_platform_test.dart --platform chrome --timeout 45s
dart run tool/test_public_config.dart
```

Edge tests (Deno installed on PATH):

```powershell
deno test --no-config --no-lock --node-modules-dir=none --allow-env --allow-net supabase/functions/tests/accounts_test.ts supabase/functions/tests/staff_recovery_test.ts supabase/functions/tests/web_platform_test.ts supabase/functions/tests/notifications_test.ts
```

Database tests use an isolated local PostgreSQL cluster only:
`python supabase/tests/run_schema_checks.py --port YOUR_LOCAL_TEST_PORT`.
The tests use synthetic Auth tables, so real Supabase mail, invite/session behavior
and Cloudflare deployment still need the staging checks above.

## Local verification completed

- Flutter analysis: no issues.
- Affected Flutter screen/auth tests passed, including code entry without a
  local email request and Admin email-change confirmation/cancellation.
- All 8 Chrome platform tests passed.
- 51 account, recovery, CORS and notification Edge Function tests passed.
- All 1,728 isolated PostgreSQL schema/workflow checks passed.
- Public configuration checks and 9 Python hosting/scanner tests passed.
- Staging web release built; Workers assets prepared and secret scans passed.

These are local results. No hosted migration, secret, Auth setting, email
template or website deployment was applied during this work.
