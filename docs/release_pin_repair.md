# Release PIN and Registrar-only claiming

## Findings (December 31, 2026)

Confirmed locally:

- Verify, Approve, Final Confirm and Release all call `request-approval-pin`,
  which calls `issue_approval_pin` and the shared email module. `release` was
  already an accepted action. There is no separate Release sender.
- The **same staff member has one 60-second cooldown across all actions**.
  Requesting a Confirm PIN, completing confirmation, then immediately asking
  for a Release PIN reproduces a denial without any second email. Waiting
  until the cooldown expires permits Release. This security limit is preserved.
- Release correctly requires Completed, all steps approved, no open holds and
  no existing release. These checks remain. PIN issuance now checks the same
  completion conditions as the Release RPC.
- Provider failures previously lost their actual reason. The app also accepted
  an Edge response without checking `sent: true`.
- Admin was allowed to release by both the authority function and Release RPC.
  Admin can now verify QR details but cannot request a Release PIN or release.

Staging checks: the endpoint's OPTIONS request returned **204** and allowed the
exact staging site origin. Private staging logs, secret values, and a signed-in
Registrar reproduction could **not** be inspected: this workspace's Supabase
CLI has no access token and no connected Supabase session. No hosted settings
or email provider were changed. A Resend test sender is a possibility, not a
confirmed diagnosis. The user's Registrar test time and provider settings are
still needed to establish the staging delivery cause.

## What changed

- The PIN sheet shows **“We couldn't send the PIN. Try again.”**, a resend
  countdown, and no enabled action after a failed send. A failed resend also
  disables the previous PIN input. Provider details never reach the screen.
- The server logs safe cause codes in `public.approval_pin_diagnostics`, readable
  only by an active, fully signed-in Admin. Logs contain the action, request/user
  IDs, stage, provider, SQLSTATE and fixed reason code. No PIN, code hash, email
  address, JWT, password or raw provider response is logged.
- Edge logs also record `approval_pin_email_accepted` when the provider accepts
  the email. Acceptance is not proof of inbox delivery; check spam/provider
  delivery records if this event appears but there is no message.
- The server rejects Admin at PIN issuance and release, even if PINs are
  disabled in settings. The web/phone UI hides the Release button for Admin,
  including when it receives an old server reply claiming release is allowed.
- Setup > Delegations can select a Registrar as the represented person. This
  grants **QR verification and Release only** to the selected signatory during
  the selected dates. It grants no verification/final-confirmation queue access.
  Admin cannot be the delegate. The delegate gets their own PIN. Expiry,
  revocation, deactivation and account setup restrictions are rechecked on the
  server. The release audit retains both the actor and represented Registrar.

## Apply SQL and deploy staging

The complete SQL is:

[`supabase/migrations/202612310037_registrar_release_and_pin_diagnostics.sql`](../supabase/migrations/202612310037_registrar_release_and_pin_diagnostics.sql)

It requires migrations through **036**, including the staff session checks.
Apply database changes before deploying functions and the website. From the
project folder in PowerShell:

```powershell
npx.cmd --yes supabase@2 login
npx.cmd --yes supabase@2 link --project-ref lkfukjomwjdanasnretx
npx.cmd --yes supabase@2 db push --dry-run
npx.cmd --yes supabase@2 db push
npx.cmd --yes supabase@2 functions deploy request-approval-pin --project-ref lkfukjomwjdanasnretx
.\scripts\deploy-web.ps1 -Env staging
```

The dry run lists pending migrations. If previous migrations were applied using
SQL Editor without updating CLI migration history, use SQL Editor to apply only
the missing migration files in order; do not rerun already-applied migrations.
Migration 037 is transactional and intended to run once. Never disable RLS,
PIN requirements or JWT validation to fix email delivery. The function uses
`verify_jwt=false` in config because it validates the bearer token itself with
Supabase Auth and then checks the live staff profile.

## Inspect staging and switch the email provider when needed

Open staging in the Supabase dashboard. Under **Edge Functions > Secrets**,
inspect the configured provider and sender. Supabase Auth's SMTP settings are
separate: changing those alone does not change approval-PIN email delivery.
The CLI can list secret names/digests, but does not reveal existing plaintext
values. Do not paste keys or passwords in chat.

If `EMAIL_PROVIDER` is missing, the shared module defaults to `resend`.
If the sender is the Resend test domain (`onboarding@resend.dev`), switch the
Edge secrets to the documented SMTP mailbox, or use a verified Resend sender.
For the requested Gmail/Workspace SMTP configuration, set:

| Edge secret | Value |
| --- | --- |
| `EMAIL_PROVIDER` | `smtp` |
| `SMTP_HOST` | `smtp.gmail.com` |
| `SMTP_PORT` | `465` |
| `SMTP_USER` | Full sending mailbox address |
| `SMTP_PASSWORD` | That mailbox's Google app password, without display spaces |
| `NOTIFICATION_FROM_EMAIL` | `EVSU Clearance <same-mailbox-address>` |

Use an actual authorized mailbox and app password. No such credentials were
available in this workspace, so the switch cannot be performed here yet.
Port 465 uses TLS; hosted Edge Functions block ports 25 and 587.
[Supabase limits](https://supabase.com/docs/guides/functions/limits).
See [the existing SMTP setup guide](email_setup.md) for app-password setup.

Alternatively, fill only those settings in the ignored `supabase/secrets.env`
file, then upload them (omitted hosted secrets stay unchanged):

```powershell
npx.cmd --yes supabase@2 secrets set --env-file supabase/secrets.env --project-ref lkfukjomwjdanasnretx
```

Do not upload the example file with blank secrets. Keep student verification,
notification-worker and other unrelated secrets intact. A provider switch
affects the shared Edge email path for all PINs and notifications.

After configuring it, the existing Admin email helper can send one test message
to an address you control outside the sender's account:

```powershell
npx.cmd --yes supabase@2 functions deploy admin-test-email --project-ref lkfukjomwjdanasnretx
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tool\test_email.ps1
```

## Diagnose the next Release attempt

Try Release once as Registrar on a Completed, unreleased test request. Note the
time. In Supabase, inspect **Edge Functions > request-approval-pin > Logs** for
`approval_pin_failed` or `approval_pin_email_accepted` around that time. In SQL
Editor, run this read-only query:

```sql
select created_at, action, stage, provider, reason, sqlstate, http_status,
       actor_id, request_id
from public.approval_pin_diagnostics
where created_at > now() - interval '24 hours'
order by created_at desc
limit 100;
```

| Reason | Meaning / next step |
| --- | --- |
| `pin_cooldown` | Another PIN was issued to this staff member in the last 60 seconds. Wait and resend. |
| `release_registrar_required` | Admin, ordinary signatory or invalid Registrar delegation. |
| `release_not_completed` | Refresh the request; release requires Completed. |
| `release_already_recorded` | Refresh; somebody already released it. |
| `release_completion_invalid` / `open_holds` | Completion or hold checks failed; do not bypass them. |
| `missing_SMTP_*` / `missing_RESEND_API_KEY` | Set the named missing Edge secret. |
| `resend_test_sender_restricted` | Resend returned 403 with a test-domain sender. Use the SMTP settings above. |
| `email_http_403` | Check Resend key, verified sender/domain and account permissions. |
| `email_http_429` | Provider quota/rate limit; wait or resolve the provider limit. |
| `smtp_authentication_failed` | Check SMTP username and app password. |
| `smtp_port_blocked` | Use port 465 for Gmail. |
| `smtp_dns_failed`, `smtp_tls_failed`, `smtp_connection_failed`, `smtp_timeout` | Check SMTP host, TLS and provider connectivity. |
| `smtp_recipient_rejected` | Provider rejected the recipient. |

There is no additional per-action email quota in `issue_approval_pin`: it uses
the shared per-user cooldown. Provider limits still apply. Earlier failures
cannot be recovered from this new table; reproduce once after deployment.

## Test after deployment

1. **Registrar:** Final Confirm a test request, then immediately Release. The
   sheet must show a clear failure/countdown. After the cooldown, Resend must
   send a Release PIN to the Registrar's own address.
2. Enter a wrong PIN: no release. Correct PIN: one release, claimant/ID-check/note
   recorded, QR becomes Already released. Try another tab: no second release.
   Also check expired PIN and five wrong attempts.
3. **Admin on desktop and phone:** verify valid, invalid and already-released
   references. Details remain readable; there is no Release button in either
   QR results or completed request details. Direct Release and PIN calls must
   be rejected, regardless of hiding the button.
4. **Delegation:** Admin creates Registrar coverage in Setup > Delegations.
   The delegate refreshes Pending and opens its QR action. The PIN goes to
   the delegate, and the release audit identifies the represented Registrar.
   Revoke/expire the delegation after sending a PIN: submitting it must fail.
5. **Email failure:** use a controlled staging SMTP failure, then restore the
   correct setting. Expect the exact generic error, disabled PIN submission,
   and an Admin-only diagnostic with the specific cause. Verify a signatory
   or Registrar cannot read the diagnostic table.
6. Verify, Approve and Final Confirm must continue to send through the same
   function. Test receiving mail at both the sender's address and a different
   permitted staff address. Check Spam if the provider accepted delivery.

Local automated commands:

```powershell
flutter analyze
flutter test --platform chrome test/qr_claiming_test.dart test/approval_pin_sheet_test.dart test/approval_repository_test.dart
.\.dart_tool\deno-editor\deno.exe test --allow-env --config supabase/functions/deno.json supabase/functions/tests/
python supabase/tests/run_schema_checks.py --port 55441
```

The last command is for the existing **isolated localhost PostgreSQL test
cluster only**, never hosted staging. It creates and drops a uniquely named
synthetic test database. Browser/Edge mocks do not prove real inbox delivery.

## Completed local verification

- `flutter analyze`: no issues found.
- Chrome widget/repository/navigation tests: 19 passed, including Admin and
  Registrar QR results at 390px and 1440px widths.
- Full Edge Function suite: 101 passed. After tightening diagnostic redaction,
  all nine PIN tests passed again, including a new sensitive-detail regression.
- Full isolated PostgreSQL suite: 1,772 checks passed, including migration 037,
  Registrar delegates, claim attachment access, Admin denial, PIN expiry/attempts,
  shared cooldown, concurrent release and Admin-only diagnostics.
- Deployment repository scan: 1,520 files checked, zero credential findings.
- Nothing was deployed and no staging secret was modified by these checks.
