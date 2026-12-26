# Check Status: attachment-list diagnosis and repair

## What was verified on December 27, 2026

Against project `lkfukjomwjdanasnretx`, using only the public app configuration:

| Check | Observed result |
| --- | --- |
| `request-attachments?action=list` preflight from `http://localhost:7357` | HTTP 204, exact `Access-Control-Allow-Origin: http://localhost:7357` |
| `cleanup-request-attachments` without its worker credential | HTTP 401 `Unauthorized`, proving the deployed handler responds |
| Anonymous direct access to `request_attachments` | HTTP 401, PostgreSQL `42501` permission denied; table exists and is not anonymously readable |
| Anonymous direct access to `student_service_diagnostics` | Same protected-table response |
| Check Status with the reference supplied in the earlier Requests screenshot | HTTP 200 |
| Attachment list with that same reference and a device UUID, from the development origin | HTTP 200, `files: []`, with the expected CORS header |

The current live list failure could not be reproduced. This confirms the list's
reference authorization and required student secret work for that request now.
It does **not** establish why the earlier attempt failed, or prove the bucket,
all policies, cleanup secret, or hosted upload works. No proof was uploaded to a
real student's request and no production settings were changed.

The initial list calls the Edge Function automatically. It does not access
Storage or send email. Therefore a missing bucket or email-provider credential
does not explain an initial list failure. Status lookup uses a different Edge
Function and a different SQL function, so status may work while attachments fail.

The CLI in this session has no Supabase access token. Private policies, migration
history and secret inventory need the owner checks below. Do not grant anonymous
table access to make these checks return HTTP 200.

## 1. Inspect the private setup

In Supabase **SQL Editor**, paste the entire contents of
[`diagnose_attachments.sql`](../supabase/setup/diagnose_attachments.sql).
It returns configuration and policy information, not student records or secrets.

Expected:

- Phase 5A is [`202612220022_request_attachments.sql`](../supabase/migrations/202612220022_request_attachments.sql).
  It creates `public.request_attachments`, enables RLS, creates its flow-only read
  policy and server-only RPCs, creates the private bucket and restrictive Storage
  policy, and schedules cleanup.
- Bucket `request-attachments`: `public=false`, limit `5242880`, MIME types
  `image/jpeg`, `image/png`, `application/pdf`.
- `request_attachments_server_only`: **RESTRICTIVE**, **ALL**, roles `anon` and
  `authenticated`, both expressions exclude this bucket. Direct client Storage
  access stays denied; the server creates authorized 60-second download links.
- `attachments_flow_read`: only authorized staff on the request's flow or
  Registrar/Admin can read ready metadata. No direct client writes.
- Current `attachment_student` has nine parameters, including optional
  `p_comment`, from migration **026**. Ordinary list/upload also work with the
  original eight-parameter Phase 5A function, but completed-claim features need 026.
- `diagnostics_admin_read` uses `clearance_private.actor_role()='admin'`.

If migrations were applied through the CLI, inspect its recorded history too:

```powershell
npx.cmd supabase login
npx.cmd supabase link --project-ref lkfukjomwjdanasnretx
npx.cmd supabase migration list --linked
npx.cmd supabase functions list --project-ref lkfukjomwjdanasnretx
npx.cmd supabase secrets list --project-ref lkfukjomwjdanasnretx
```

Manual SQL Editor runs may not appear in CLI migration history. Do not replay 022
over an existing schema or run a blanket database push based only on that history.
If the attachment table/RPCs are absent, apply the missing migration files **once,
in numeric order**, beginning with 022 after prerequisites 001–021. Keep later
migrations through 033 in order too. Do not paste just the `CREATE TABLE` portion.

If the table/RPCs exist and only the bucket or Storage policy is missing/wrong,
paste [`repair_attachment_storage.sql`](../supabase/setup/repair_attachment_storage.sql).
This restores the private bucket settings and restrictive policy without deleting
files or granting access. It is unnecessary when the inspection already matches.

## 2. Install the private diagnostics and deploy

The existing 033 diagnostics table was observed on this project. Inspect its
definition with the SQL above; if 033 is missing in another project, apply the
full [`033 migration`](../supabase/migrations/202612260033_student_service_diagnostics.sql)
after its prerequisites first.

Paste all of [`202612270034_attachment_diagnostics.sql`](../supabase/migrations/202612270034_attachment_diagnostics.sql)
into SQL Editor and run it. This extends the permitted diagnostic action names;
it does not change attachment permissions, reference rules, or rate limits.

Then run from the project folder in PowerShell (each command on its own line):

```powershell
npx.cmd supabase login
npx.cmd supabase secrets set DEVELOPMENT_WEB_ORIGINS=http://localhost:7357 --project-ref lkfukjomwjdanasnretx
npx.cmd supabase functions deploy request-attachments --project-ref lkfukjomwjdanasnretx
npx.cmd supabase functions deploy cleanup-request-attachments --project-ref lkfukjomwjdanasnretx
```

The development-setting command replaces that setting's value; include any other
development loopback origins you still need as a quoted comma-separated list.
Keep `ALLOWED_WEB_ORIGINS` for production website origins, separately. Do not use
`*`. If localhost is currently in `ALLOWED_WEB_ORIGINS`, remove just that entry
after the development setting is installed, preserving every production address.
Both functions include the updated shared code when deployed. Their existing
`verify_jwt=false` settings in `supabase/config.toml` are intentional: the student
handler checks the reference and limits, staff downloads validate staff JWTs, and
the cleanup handler checks its worker credential. Do not change these to bypass a
failure elsewhere.

In **Edge Functions → Secrets**, confirm:

| Setting | Used for |
| --- | --- |
| `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_ANON_KEY` | Supabase-provided server configuration; never put service credentials in Flutter |
| `STUDENT_VERIFICATION_SECRET` | At least 32 characters; same existing value as student verification. Live list success indicates it is presently usable. Do not rotate it as a troubleshooting step. |
| `DEVELOPMENT_WEB_ORIGINS` | Exact development origins, including `http://localhost:7357` |
| `ALLOWED_WEB_ORIGINS` | Exact production origins, comma separated |
| `NOTIFICATION_WORKER_SECRET` | Cleanup only; must match Vault's `notification_worker_secret` |

Vault also needs `notification_project_url`. Secret names/digests in CLI output
confirm presence, not correct values. Inspect or set missing credentials through
the Dashboard, without sharing their values. Upload notification delivery uses
the separate notification worker and its existing Resend/SMTP configuration;
listing and file storage do not require an email-provider credential.

## 3. Reproduce once, then inspect the reason

Start the current local build and use a test request:

```powershell
flutter run -d chrome --web-port 7357 --dart-define-from-file=env/web.json
```

Open Check Status and click **Refresh attachments** once. In browser DevTools →
Network inspect `request-attachments?action=list`: the expected response is HTTP
200 with `files` (an empty array is normal before the first upload). Keep request
bodies, references and signed URLs private. If the browser is running an older
build, stop that Flutter run and relaunch before comparing its behavior.

In the owner's SQL Editor, run:

```sql
select last_seen, action, stage, reason, occurrences
from public.student_service_diagnostics
where action like 'attachment_%'
order by last_seen desc
limit 30;
```

Only active, fully set-up Admin sessions can read this table through the app API;
the database owner can inspect it in SQL Editor. Staff/Registrar/anonymous users
cannot read it, and only the server can call the logging RPC. Entries aggregate
per minute and expire after 14 days. They contain fixed reason codes, not emails,
reference numbers, file names, paths, PINs, tokens, or raw provider responses.

| Stage / reason | Exact next step |
| --- | --- |
| `configuration / missing_or_short_verification_secret` | Restore the existing `STUDENT_VERIFICATION_SECRET` in Edge secrets; do not create a different value for attachments. |
| `ingress / missing_or_invalid_managed_ip` | Check the managed gateway/proxy supplies and overwrites `cf-connecting-ip`. Keep failing closed; never trust a body field or add a client-supplied IP fallback. |
| An RPC stage / `PGRST202` | Required function/signature is missing or schema cache is stale. Inspect the RPC list, apply the missing migration(s), then `notify pgrst, 'reload schema';`. |
| An RPC stage / `42P01` | Required relation is missing. Apply the missing full migration in order. |
| An RPC stage / `42501` | Compare grants with the migrations and check the deployed service client credentials. Do not grant anon access. |
| An RPC stage / `PGRST203` | Unexpected overloaded RPC signatures. Compare against 022/026; do not delete a function blindly. |
| An RPC stage / `database_transport_error` or `database_error` | Inspect database availability and Edge logs at that time; retry after the outage. |
| `attachment_rate_limit / ip_rate_limited` | Wait for the normal 15-minute window; do not clear the limits. |
| `attachment_student / reference_limit_or_state_denied` | Use the exact reference for the request. Check the shared failed-lookup limit and whether that action is allowed in its current state. SQL intentionally does not distinguish these failures to the student. |
| `storage_upload` or `storage_sign` / `bucket_not_found` or `storage_http_404` | Inspect the private bucket/object; use the bucket repair SQL only if configuration is missing/wrong. |
| Storage stage / `storage_http_401` or `storage_http_403` | Check server credentials and Storage configuration. Keep the bucket private and restrictive client policies intact. |
| `attachment_finalize / object_missing_or_state_changed` | Upload could not publish, or completion/void/release won the race. Refresh status; do not force-finalize it. |

CORS rejection, a missing deployment, or gateway rejection can happen before the
handler can write to the database. Inspect Network and Edge logs in that case.
The handler logs `attachment_origin_denied` without echoing the origin; missing
platform credentials log `attachment_bootstrap_failure`. If the diagnostic RPC
itself is unavailable, logs show `student_diagnostic_write_failed`; apply 033/034.
A disconnected browser cannot produce a server diagnostic.

## 4. Checks to run

Optional repeatable public checks (no privileged key):

```powershell
python supabase/tests/diagnose_attachments_web.py
python supabase/tests/diagnose_attachments_web.py --check-reference
```

The second command privately prompts for an existing **test** reference and checks
status and attachment listing, printing only counts and status codes. It consumes
normal request budgets; it does not upload a file or send mail.

Then test in the browser:

1. A new test request shows an empty list without an error. Refresh still works.
2. Upload a small real PDF, then JPG/PNG. Each appears after upload and refresh;
   its download opens. Remove a test proof before completion and refresh again.
3. A renamed non-PDF file and a file over 5 MB fail. The eleventh live/reserved
   file fails. Do not change server limits for this test.
4. An unrelated or deactivated staff account cannot view/download the files;
   authorized flow staff and Registrar can. Direct anonymous table/Storage access
   stays blocked. No file name or contents appear in notification text.
5. Test an invalid reference last: listing/upload must fail generically. Repeated
   failed lookups share the five-failures-per-15-minute status-lookup budget.
6. Complete a test request: normal proof upload/removal becomes unavailable;
   authorized existing downloads still work. Claim attachments use their separate
   completed-request flow.

Local validation for this change: 84 Edge tests and all 16 function entrypoints
type-checked; 16 diagnostic/repair SQL checks and 326 workflow/security SQL checks
passed, including reference-authorized proof reservations and publication;
`flutter analyze --no-pub`
reported no issues. Local SQL uses a disposable database with Storage stubs;
real Storage upload, signed-link expiry and cleanup still require the hosted
browser checks above. This change has not been deployed automatically.
