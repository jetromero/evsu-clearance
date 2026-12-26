# Request attachments: deploy and test

This backend phase adds one migration and two Edge Functions. It does not add an
upload screen or change the reference lookup rules. Existing request IDs, approvals,
comments, holds and notifications stay linked to their requests.

## Deploy

1. In Supabase **SQL Editor**, run the entire file
   [`202612220022_request_attachments.sql`](../supabase/migrations/202612220022_request_attachments.sql).
   Apply migrations 001–021 first. This migration commits; run it once.
2. In **Edge Functions → Secrets**, confirm these existing secrets are configured:
   - `STUDENT_VERIFICATION_SECRET`: the same secret used for student verification.
   - `ALLOWED_WEB_ORIGINS`: exact production website origins, comma separated.
   - `DEVELOPMENT_WEB_ORIGINS`: `http://localhost:7357` for the local website,
     kept separate from production. No wildcard or trailing slash.
   - `NOTIFICATION_WORKER_SECRET`: the existing server-only notification worker secret.
   Keep the existing email provider configuration; upload emails use its outbox.
3. In **Database → Vault**, confirm `notification_project_url` contains the project
   URL and `notification_worker_secret` matches `NOTIFICATION_WORKER_SECRET` exactly.
   See [notification setup](notifications_setup.md#7-connect-supabase-vault-and-enable-the-schedule).
   Never copy worker/service-role secrets into Flutter or browser code.
4. From PowerShell in this project, deploy to the linked Supabase project:

   ```powershell
   npx.cmd supabase functions deploy request-attachments
   npx.cmd supabase functions deploy cleanup-request-attachments
   ```

   If this checkout is not linked yet, first run:

   ```powershell
   npx.cmd supabase login
   npx.cmd supabase link --project-ref YOUR_PROJECT_REF
   ```

   `supabase/config.toml` disables gateway JWT checks for these two endpoints.
   Each endpoint performs its own authorization: student reference, verified staff
   JWT, or server worker secret. Deploy `send-notifications` and configure its
   existing schedule if notification delivery has not already been set up.

## API

All operations use POST at `/functions/v1/request-attachments?action=ACTION`.
References belong in the body, never the URL. Browser requests must come from an
allowed origin. Students need no account or Auth token. The Supabase client may
send its public anon key; it is not authorization for these operations.

| Action | Body | Result |
| --- | --- | --- |
| `upload` | Multipart: `reference`, `device_id` (persistent random UUID), one `file` | `{id, uploaded:true}` |
| `list` | JSON: `reference`, `device_id` | `{files:[{id,original_name,size,created_at}],can_modify}` |
| `view` | JSON: `reference`, `device_id`, `attachment_id` | `{url,expires_in:60}` |
| `remove` | JSON: `reference`, `device_id`, `attachment_id` | `{removed:true,queued:false}`, or HTTP 202 with `queued:true` while Storage deletion retries |
| `staff-view` | JSON: `attachment_id`; `Authorization: Bearer STAFF_ACCESS_TOKEN` | `{url,expires_in:60}` |

Staff may list ready metadata from `request_attachments` filtered by `request_id`;
RLS limits it to active staff in the saved flow (with department matching), the
Registrar and Admin. Password setup/recovery sessions have no access. Every
download goes through the Edge Function; even staff cannot create signed URLs
directly through Storage. A signed link is a temporary bearer link valid for 60
seconds and forces download. Viewing attempts that pass authorization are audited.

Possession of a request's reference is the student's authorization, as with Check
Status. The device UUID is for throttling, not an additional login. Students see
only student-uploaded files for that reference. Upload/removal stop at completion;
listing/downloading remain read-only until retention removes the files.

Limits: 5 MiB (5,242,880 bytes) per file, 10 live/reserved files per request,
60 attachment operations per IP per 15 minutes, and the existing shared limit of
5 failed reference lookups per device/IP per 15 minutes. JPG/JPEG, PNG and PDF are
accepted only when their signature matches their extension. File content types
are set by the server, and paths use random UUIDs. Client-supplied paths are ignored.

## Quick upload test (PowerShell)

Use a test request and a real small PDF. Replace the two values marked below.
The public settings file is already used by the Flutter web launch command.

```powershell
$settings = Get-Content .\env\web.json -Raw | ConvertFrom-Json
$attachmentEndpoint = $settings.SUPABASE_URL.TrimEnd('/') + '/functions/v1/request-attachments'
$reference = 'PASTE_A_TEST_REQUEST_REFERENCE'
$device = [guid]::NewGuid().ToString()
$file = 'C:\path\to\test-proof.pdf'
curl.exe --fail-with-body --request POST "$attachmentEndpoint`?action=upload" --form-string "reference=$reference" --form-string "device_id=$device" --form "file=@$file"
$body = @{ reference=$reference; device_id=$device } | ConvertTo-Json
$files = Invoke-RestMethod -Method Post -Uri "$attachmentEndpoint`?action=list" -ContentType 'application/json' -Body $body
$files
$attachmentId = $files.files[0].id
$body = @{ reference=$reference; device_id=$device; attachment_id=$attachmentId } | ConvertTo-Json
$download = Invoke-RestMethod -Method Post -Uri "$attachmentEndpoint`?action=view" -ContentType 'application/json' -Body $body
Start-Process $download.url
# Run when ready to remove this test file:
Invoke-RestMethod -Method Post -Uri "$attachmentEndpoint`?action=remove" -ContentType 'application/json' -Body $body
```

For a staff download, send the `staff-view` request with a signed-in test staff
member's access token. Do not use a service-role key for this test.

## What to test

1. Upload real JPG, PNG and PDF files. Check the private bucket contains UUID
   paths, and the table stores the original name and size against the right request.
2. Reject an executable/text file renamed `.pdf`, a JPEG renamed `.png`, an empty
   file, anything over 5 MiB, and the 11th file. Try simultaneous uploads near the
   10-file limit. Rejected files must not appear as ready attachments.
3. Try a wrong/old reference and another request's attachment ID. All failed
   reference lookups return the generic failure message. Five failures also block
   Check Status on that device/IP for 15 minutes. Test this last or use a separate
   test device/IP. A browser on an unlisted origin must be denied.
4. Confirm the flow's staff, Registrar and Admin can download; an unrelated staff
   member, wrong department, inactive account and password-setup account cannot.
   Direct Storage downloads must fail. Generate a new signed URL and check it
   fails after 60 seconds (use a fresh HTTP request, not an already downloaded file).
5. Remove a student's file before completion. Once completed, reject new uploads
   and removals; keep the remaining files readable. Check audit entries for upload,
   authorized viewing and removal. Existing approvals and request links stay intact.
6. Upload with an open hold and at the current signatory's step. That signatory
   should get one bell notice and one email per upload, even when they are both
   the hold owner and current signatory. Text must be exactly
   “A student uploaded a proof. Open the system to view it”, with no file name.
7. In a **test project**, use completed test requests dated 179 and 181 days ago.
   Trigger cleanup using the SQL below. The newer file stays; the older file's
   bytes disappear and an `attachment_expired` system audit remains. Run it again
   to confirm no duplicate deletion audit. Do not change real completion dates.

   ```sql
   select clearance_private.invoke_attachment_cleanup();
   select jobname, schedule, active from cron.job
   where jobname = 'clearance-attachment-cleanup';
   select status, return_message, start_time from cron.job_run_details
   where jobid = (select jobid from cron.job where jobname='clearance-attachment-cleanup')
   order by start_time desc limit 5;
   ```

   Also inspect the `cleanup-request-attachments` Function logs/HTTP result.
   A successful cron SQL call only means the HTTP call was enqueued, not that
   Storage deletion succeeded. Its response reports `removed` and `pending_retry`.

Cleanup runs hourly at minute 17 UTC, processing up to 100 files per invocation.
It queues files when `completed_at` is at least 180 days old, and retries deletion
failures. It also removes abandoned upload reservations older than one hour.
Pending/failed deletions keep a slot reserved until Storage confirms removal.
Metadata tombstones and audit records remain; Storage bytes are removed through
the API. An upload interrupted between Storage and database publication is never
exposed as ready and is reclaimed by this worker.

## Local checks

```powershell
flutter analyze
Push-Location supabase/functions
..\..\.dart_tool\deno-editor\deno.exe task check
..\..\.dart_tool\deno-editor\deno.exe task test
Pop-Location
# Only with an isolated local PostgreSQL cluster listening on this port:
python supabase/tests/run_schema_checks.py --port 55439
```

The database harness uses local Storage/cron stubs. It verifies permissions,
transactions, limits, notification contents and retention selection. Real hosted
Storage deletion, signed URL expiry, cron HTTP and email delivery need the deployed
tests above. File signature checks do not perform malware scanning.
