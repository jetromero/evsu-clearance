# Localhost student form diagnosis and repair

## Observed against the project in env/web.json

Read-only checks returned seven active programs, seven programs after the active
department join, five active departments, one open term, two active document types
and three active purposes. All anonymous reads returned HTTP 200. No public-read
policy change is justified by these results; do not disable RLS or grant access to
student records. The Program query has included `departments!inner(is_active)` and
both active filters since commit `8d25ea8` (October 28), not the latest audit.

Both OTP endpoints returned **403 without Access-Control-Allow-Origin** for
`http://localhost:7357`. Send-code returned 204 for an origin-free OPTIONS request.
The endpoints are reachable and rejecting this development origin, rather than
returning a missing-function 404. Their exact deployed source version and email
secrets could not be inspected: CLI reports “Access token not provided.”
No mail was sent, and no hosted settings/data/deployments were changed.

The form also incorrectly blamed programs/terms whenever the separate consent
settings provider was loading or failed. That warning now depends only on missing
programs/terms, with a Reload programs and terms button. The reported empty menu
was not reproducible through the live public query; it remains necessary to inspect
the browser's exact network response after restarting the current build.

## Apply the repair

1. In Supabase SQL Editor, apply migrations through 032 if not already done.
   Then paste the **entire contents** of
   `supabase/migrations/202612260033_student_service_diagnostics.sql` and run once.
   This adds Admin-only diagnostics; it does not relax existing public policies.
2. Open PowerShell in this project. Replace `YOUR_PROJECT_REF` with the project
   reference from the Supabase Dashboard (the hostname before `.supabase.co`).

```powershell
npx.cmd supabase login
npx.cmd supabase functions list --project-ref YOUR_PROJECT_REF
npx.cmd supabase secrets list --project-ref YOUR_PROJECT_REF
npx.cmd supabase secrets set DEVELOPMENT_WEB_ORIGINS=http://localhost:7357 --project-ref YOUR_PROJECT_REF
npx.cmd supabase functions deploy --project-ref YOUR_PROJECT_REF
```

The final command deploys the project's functions so they all receive the shared
CORS change. `supabase/config.toml` supplies their JWT gateway settings; handlers
retain their own authentication/authorization. Existing **ALLOWED_WEB_ORIGINS**
remains the production list: preserve its existing exact HTTPS origins. The new
**DEVELOPMENT_WEB_ORIGINS** is an explicit comma-separated loopback HTTP list,
default empty; it rejects wildcards, LAN hosts and arbitrary websites. Keep it
empty on a production-only project. A shared test project can opt into localhost.
If the old production list contains localhost, move that entry into the development
setting while preserving every real production origin.

3. Check secret **names**, not values, against the chosen provider:

| Common | Resend | SMTP |
| --- | --- | --- |
| STUDENT_VERIFICATION_SECRET (at least 32 random characters), NOTIFICATION_FROM_EMAIL | EMAIL_PROVIDER=resend, RESEND_API_KEY | EMAIL_PROVIDER=smtp, SMTP_HOST, SMTP_PORT, SMTP_USER, SMTP_PASSWORD |

Use Supabase Dashboard → Edge Functions → Secrets to add only missing values.
Preserve an existing verification secret; rotating it invalidates outstanding
student codes/tokens. For a new secret, use a password manager's random generator.
Supabase supplies SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY and SUPABASE_ANON_KEY to
hosted functions. Never place email/service secrets in env/web.json or Flutter.
Resend needs an authorized sender/domain; SMTP needs valid provider credentials
and the supported secure port (Gmail: 465). See `docs/email_setup.md` for the
project's provider setup. Secret presence alone does not prove delivery works.

Alternatively edit an already git-ignored `supabase/secrets.env` locally, then:

```powershell
npx.cmd supabase secrets set --env-file supabase/secrets.env --project-ref YOUR_PROJECT_REF
```

4. Stop the old Flutter run and start the current source, then refresh the browser:

```powershell
flutter run -d chrome --web-port=7357 --dart-define-from-file=env/web.json
python supabase/tests/diagnose_student_web.py
```

The probe should still show seven programs (unless configuration changes), and
both OPTIONS responses should now be 204 with the localhost allowed-origin header.
Then try Send code once with your test inbox; enter that received code to test
Verify. Respect the 60-second resend cooldown and existing send budgets.

## SQL to inspect the real failure

After migration 033 and redeployment, retry the failing action, then paste:

```sql
select last_seen, action, stage, reason, occurrences
from public.student_service_diagnostics
order by last_seen desc
limit 50;
```

SQL Editor uses the project owner's administrative connection. In the application,
only an active, password-complete, non-recovery Admin can SELECT this table.
Registrar, signatories and anonymous users cannot read it; only the service-role
logging RPC can write. There is no public logging endpoint or arbitrary-message
field. Repeated reasons aggregate per minute; rows expire after 14 days.

| Reason/stage | Fix |
| --- | --- |
| missing_or_short_verification_secret | Configure STUDENT_VERIFICATION_SECRET; never put it in the client. |
| missing_or_invalid_managed_ip | Check the hosting ingress. Do not trust a browser-supplied X-Forwarded-For or disable IP limits to get past this. The current handler requires the managed cf-connecting-ip header. |
| PGRST202 / 42883 at a named RPC | Apply the required migrations to the same project, then `notify pgrst, 'reload schema';`. |
| 42501 at a named RPC | Inspect its EXECUTE grants for service_role and restore the intended migration grants, not blanket table permissions. |
| missing_RESEND_API_KEY, missing_SMTP_PASSWORD, etc. | Set the named provider secret. |
| email_http_401 / email_http_403 | Check Resend credentials, sender verification and provider permissions. |
| smtp_delivery_unavailable / smtp_timeout | Check SMTP credentials, host, supported port and connectivity in the provider dashboard. |

Logs retain the failing stage and safe internal reason/SQLSTATE, not arbitrary
Postgres/provider messages which can include private data. User-facing errors stay
generic. If the database/logging RPC itself is unavailable, Edge logs contain
`student_diagnostic_write_failed`. If core service credentials cannot initialize,
they contain `student_service_bootstrap_failed`. CORS rejects are intentionally
handled before privileged clients/database access and produce `student_origin_denied`
in Edge logs, not table writes. Missing-function/gateway failures likewise occur
before application logging can run.

## If Program is still empty

Run `supabase/setup/diagnose_student_options.sql` in SQL Editor; it is read-only
and tests counts as anon as well as owner. In Chrome Network, reload the form and
inspect the request containing `programs?select=`. Compare its host with
env/web.json and record status and array length only. Do not share Authorization
headers or an unredacted HAR. With seven returned rows, inspect the current UI/build;
with zero, compare active department flags and policies using the supplied SQL;
with an error, inspect that response. Also check the consent `app_settings` requests:
documents can load successfully before a later consent query fails. Do not create
duplicate program rows or remove the active-department join as a workaround.

## Validation of these source changes

80 Edge tests, 22 student Flutter tests and 11 isolated database diagnostic-access
checks passed. All 16 Edge entry points type-check; `flutter analyze` reports no
issues. Hosted changes remain unapplied until the steps above are run.
