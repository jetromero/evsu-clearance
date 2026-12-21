# Shared application email: Resend or Gmail SMTP

All application email sent by `send-notifications`, `login-alert`, and
`admin-test-email` uses `supabase/functions/_shared/email.ts`. Future Edge Functions
should import `sendEmail` from this module too. The recipient has no domain
allowlist: Gmail, EVSU, Outlook, Yahoo, and other valid addresses are accepted.
Account-creation email policies remain separate. Provider restrictions, quotas,
spam filtering, and invalid inboxes can still prevent delivery.

Secrets belong in **Supabase Dashboard > Edge Functions > Secrets**, never in the
Flutter `.env`, Dart defines, or Git. Set `EMAIL_PROVIDER` to `resend` or `smtp`.
If omitted, it defaults to Resend to preserve existing deployments. Switching is
manual; there is no automatic cross-provider resend after an uncertain failure.

Supabase Auth generates password-reset/invite emails itself. Its SMTP settings
under **Authentication** are separate from this application sender. This change
does not replace Supabase Auth's mail delivery.

## A. Resend with a verified domain

1. Create/sign in to your [Resend account](https://resend.com/).
2. Open **Domains > Add domain**. Use a domain/subdomain the school controls,
   such as `notify.YOUR-SCHOOL-DOMAIN`. You cannot verify `gmail.com` as your domain.
3. Ask the school's domain administrator to add the exact DNS records Resend
   displays for sending (including DKIM and SPF/return-path records). Do not
   replace the school's existing mail-receiving MX records. Wait for **Verified**.
   Follow [Resend's domain instructions](https://resend.com/docs/dashboard/domains/introduction).
4. In **API Keys**, create a sending key limited to this domain where available.
5. In Supabase **Edge Functions > Secrets**, add:

   | Secret | Value |
   | --- | --- |
   | `EMAIL_PROVIDER` | `resend` |
   | `RESEND_API_KEY` | Your private Resend API key |
   | `NOTIFICATION_FROM_EMAIL` | `EVSU Clearance <clearance@notify.YOUR-SCHOOL-DOMAIN>` |

6. Deploy the three functions using the commands below, then send a test to an
   inbox you control outside the verified domain. Use your verified sender rather
   than `onboarding@resend.dev`, whose testing restrictions prevent general delivery.
7. Check the recipient inbox/spam folder and Resend's delivery dashboard.

Resend's free transactional allowance is **100 emails/day and 3,000/month**;
sent and received mail count toward it. Daily reset is midnight UTC (8 AM Manila).
Check your account plan for current allowances and sending-rate limits.
[Resend quotas](https://resend.com/docs/knowledge-base/account-quotas-and-limits).

## B. Gmail SMTP with an app password (fallback)

1. Use a dedicated Gmail account controlled by the school, or an approved Google
   Workspace mailbox. Avoid sharing a personal mailbox's credential.
2. Open that account's **Google Account > Security > 2-Step Verification** and
   enable it.
3. Open [App passwords](https://myaccount.google.com/apppasswords). Create one
   named **EVSU Clearance**. Save the displayed app password in Supabase; enter
   its characters without display spaces. Do not use the normal Google password.
4. If App passwords is missing, the account may be managed by school policy,
   use security-key-only verification, or have Advanced Protection. Ask the
   Workspace administrator or use Resend. Google revokes app passwords after an
   account-password change; generate a replacement then.
   [Google's app-password guide](https://support.google.com/accounts/answer/185833).
5. Add/update these **Supabase Edge Function secrets**:

   | Secret | Value |
   | --- | --- |
   | `EMAIL_PROVIDER` | `smtp` |
   | `SMTP_HOST` | `smtp.gmail.com` |
   | `SMTP_PORT` | `465` |
   | `SMTP_USER` | Full sending Gmail/Workspace address |
   | `SMTP_PASSWORD` | The generated app password |
   | `NOTIFICATION_FROM_EMAIL` | `EVSU Clearance <SAME-ADDRESS-AS-SMTP_USER>` |

6. Use the authenticated mailbox as sender. Another sender address needs a
   separately authorized Gmail alias; Gmail may rewrite an unauthorized From.
7. Deploy if not already deployed and run the test below. Test both Gmail and an
   external inbox you control. No recipient-domain restriction is added by this app.
8. To return to Resend, restore `EMAIL_PROVIDER=resend` and the verified-domain
   `NOTIFICATION_FROM_EMAIL`, ensuring the Resend key is present. No code edit is needed.

**Use port 465.** It starts with TLS and validates the server certificate.
Supabase's hosted Edge Functions block outbound ports **25 and 587**. The module
rejects those ports with `smtp_port_blocked`. Other providers can use an allowed
alternative port with mandatory STARTTLS, for example 2525 if they support it.
[Google SMTP settings](https://developers.google.com/workspace/gmail/imap/imap-smtp),
[Supabase limits](https://supabase.com/docs/guides/functions/limits).

### Gmail daily limits

| Account | Published message allowance per user |
| --- | --- |
| Personal Gmail | Up to 500/day |
| Paid Google Workspace | Up to 2,000/day |
| Workspace trial | Up to 500/day |

Google uses a rolling 24-hour window and shares the account's allowance across
all clients. Recipient limits and anti-abuse restrictions also apply; these are
ceilings, not guaranteed throughput. This module sends one recipient per message.
Every status change, login alert, reminder, and manual test consumes capacity.
[Google's SMTP limits](https://developers.google.com/workspace/gmail/imap/imap-smtp).

Personal Gmail can stop sending for **1–24 hours** after a limit is reached.
New accounts, bounces, or suspicious activity can cause earlier restrictions.
Use Gmail for modest testing/fallback volume; plan capacity for all clearance steps.
[Gmail sending-limit help](https://support.google.com/mail/answer/22839).

## Deploy

From PowerShell in the project folder, run the Supabase CLI through `npx.cmd`.
This works without a global `supabase` command and avoids PowerShell's npm script
execution-policy issue. Node.js 20 or newer is required. Version 2 matches this
project's existing `supabase/config.toml`; a CLI version 3 migration is separate.
The first command downloads the CLI if needed and prints its version.

```powershell
npx.cmd --yes supabase@2 --version
npx.cmd --yes supabase@2 login
npx.cmd --yes supabase@2 link --project-ref YOUR_PROJECT_REF
npx.cmd --yes supabase@2 functions deploy send-notifications
npx.cmd --yes supabase@2 functions deploy login-alert
npx.cmd --yes supabase@2 functions deploy admin-test-email
```

Replace `YOUR_PROJECT_REF` with the project ID in Supabase's project settings
(the part before `.supabase.co` in your project URL). Complete the login prompts
in your own terminal/browser; do not share the login token in chat.

No database migration is added. Existing notification queue migrations and cron
setup must already be installed for automatic mail; see [notifications setup](notifications_setup.md).
Keep `NOTIFICATION_WORKER_SECRET` and Firebase configuration as already configured.
The workers remain server-only endpoints. The test endpoint independently validates
the bearer token with Auth and checks the current active Admin profile, completed
password setup, and absence of a recovery session. An anon key alone cannot send.
Browser callers also need an origin in `ALLOWED_WEB_ORIGINS`; the PowerShell helper
does not send an Origin header.

## Send a test to an address you type

From the project folder:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tool\test_email.ps1
```

This bypass applies only to this invocation of the local script. The script asks
for the Supabase project URL, public key, Admin login email, destination email,
and Admin password (hidden while typing). It signs in, sends **one** test email,
then signs out that test session. It does not print passwords, access tokens,
or email bodies. Signing in also creates the normal queued login alert, so you
may receive that separately when the cron worker runs.

The endpoint contract for an already authenticated Admin client is:

```text
POST /functions/v1/admin-test-email
Authorization: Bearer <ADMIN_ACCESS_TOKEN>
apikey: <PUBLIC_PUBLISHABLE_OR_ANON_KEY>
Content-Type: application/json

{"to":"recipient@example.com"}
```

A successful reply has `accepted: true`. This means the provider accepted the
message, not guaranteed inbox delivery. The test uses fixed text and cannot be
used to submit arbitrary subjects, sender addresses, or message bodies.
Each manual test invocation is a new send; click/run once and check delivery.

Test checklist:

1. With Resend selected, send to a Gmail inbox and another external address you
   control. Check the EVSU test subject and configured sender.
2. Switch to Gmail SMTP, including changing the sender, and repeat. Check Spam.
3. Try a Signatory or Registrar account in the helper: expect HTTP 403 and no
   test email. An inactive Admin or Admin requiring password setup also fails.
4. Sign in normally as staff: wait for the existing login-alert scheduler and
   confirm a login email arrives using the selected provider.
5. Make one test request status change. Confirm the usual safe student message
   arrives once, and that mobile push still follows its previous behavior.
6. Re-run the worker without a new event: already-sent queue rows should not send
   again. Check only safe queue fields in SQL Editor:

   ```sql
   select id, notification_type, channel, status, attempt_count, last_error, sent_at
   from public.notification_log
   order by created_at desc limit 30;
   ```

## Failures and retries

The module never logs secrets, addresses, message bodies, or raw provider errors.
Nodemailer logging/debugging are disabled. Workers store only short error codes;
the Admin test returns a safe code on failure. Examples:

| Code | What to check |
| --- | --- |
| `missing_SMTP_PASSWORD` (or another `missing_...`) | Add that secret in Supabase. |
| `email_invalid_provider` | Use `resend` or `smtp`. |
| `email_invalid_sender` | Use one valid sender; display name is optional. |
| `email_http_403` | Resend key, verified domain and account sending permission. |
| `email_http_429` | Resend quota/rate limit; wait or change plan. |
| `smtp_port_blocked` | Use 465 for Gmail. |
| `smtp_delivery_unavailable` | Host/user/app password, Google account access, quota, TLS or connection failure. |
| `smtp_timeout` | SMTP did not finish within ten seconds. Check provider status and quota. |
| `smtp_recipient_rejected` | Check the recipient address/provider restrictions. |

The existing queue deduplicates events and claims rows using leases. Resend keeps
the existing `clearance/<queue-id>` idempotency key (provider window: **24 hours**).
[Resend idempotency](https://resend.com/docs/dashboard/emails/idempotency-keys).
SMTP keeps a stable Message-ID, but SMTP has no general idempotency guarantee.
A disconnect/crash after acceptance and before the queue records success can cause
a duplicate on retry. Switching providers during an uncertain send can do the same.
Do not blindly replay previously accepted events.

Temporary failures use the existing bounded retry schedule (up to six attempts).
A Gmail daily block can last longer than that schedule, leaving failed rows;
after the quota resets, review and retry only confirmed-unsent rows using the
procedure in the notification guide. Neither the module nor Gmail provides an
unlimited or guaranteed-delivery queue.

## Automated verification

```powershell
npx.cmd --yes --package deno deno task --config supabase/functions/deno.json check
npx.cmd --yes --package deno deno task --config supabase/functions/deno.json test
flutter analyze
```

Tests use fake providers and accounts. They verify the provider switch, TLS settings,
external recipients, safe failures, stable retry identifiers, Admin access, and the
existing worker/student-email behavior. Live Gmail authentication and Resend inbox
delivery require your secrets and deployed project; they are not simulated guarantees.
