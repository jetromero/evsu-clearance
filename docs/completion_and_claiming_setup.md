# Completion, QR verification and claiming

For the current Registrar-only release permissions and PIN delivery repair,
also apply [migration 037 and its deployment steps](release_pin_repair.md).
The original migration 026 setup below is retained for initial installations.

Apply **one migration**, `supabase/migrations/202612250026_completion_and_claiming.sql`,
in the Supabase SQL Editor after migrations 001–025. Paste and run the entire file.
It runs in a transaction and commits. Existing request IDs, approvals, attachments,
audit links and release records are preserved.

The physical `request_releases` table becomes `releases`; `request_releases` remains
a read-only, RLS-protected compatibility view for the existing Release UI. There
is one release record per request. The underlying request status stays `completed`
to preserve existing screens/queries; `verify_qr` reports `released` when a release
record exists. Both names refer to the same records, not separate release systems.

Deploy the updated upload function from PowerShell in the project folder:

```powershell
npx.cmd supabase functions deploy request-attachments
```

If the earlier PIN and retention functions have not been deployed yet:

```powershell
npx.cmd supabase functions deploy request-approval-pin
npx.cmd supabase functions deploy cleanup-request-attachments
```

These reuse the configured email provider, `STUDENT_VERIFICATION_SECRET`,
`ALLOWED_WEB_ORIGINS`, and retention worker/Vault secrets. No new client secret or
public bucket is needed. This change has not been applied to your hosted project.

## What the server enforces

- Final confirmation requires at least one saved flow step, every step approved,
  and no open hold. A database trigger also rejects invalid completion writes.
  Completed approval records cannot be edited/deleted. Existing historical
  inconsistent rows are not silently repaired: QR verification rejects them.
- With migration 037, active Registrar/Admin accounts can call `verify_qr`, but
  Admin is read-only. Release requires Registrar authority or an active Registrar
  release delegation. Anonymous callers and ordinary signatories cannot retrieve
  QR details. Password setup and recovery-session restrictions remain enforced.
- Release checks authority and completion again, uses the existing PIN policy
  (`approval_pin_required=true`, grace `0` by default), and records claimant, ID
  check, note, staff identity snapshot and time. Duplicate/concurrent releases fail.
- Students can add completed comments only between Completed and Released. Each
  comment is 1–2000 characters and may have one file. Use separate comments/files
  for an authorization letter and ID, or a combined PDF. A comment is required for
  each claim upload. Comments/files cannot be edited or removed after completion.
- Claim files share the private bucket, signature and extension validation,
  random names, 5 MB limit, ten-file request cap, 60-second signed URLs and existing
  180-days-after-completion cleanup. Claim uploads close at that retention deadline.
  Comments and audit history remain after files expire; `attachment_available`
  becomes false. Failed uploads are cleaned by the existing abandoned-upload worker.
- Reference validation, failed-lookup limits, per-IP rate limits and CORS remain in
  force. Claim text/file names never enter email, push or bell messages. This phase
  adds no new notification event.

This is the backend phase: QR scanning/rendering/download and the completed-comment
form are not added to Flutter here. The existing PIN Release UI remains compatible.
Use the API examples below to test the new backend before its screens are connected.

## API calls

`POST /functions/v1/request-attachments?action=completed-comment` accepts JSON:

```json
{"reference":"EVSU-XXXX-XXXX-XXXX","device_id":"DEVICE_UUID","comment":"My representative will bring the authorization letter and ID."}
```

Success: `{"id":"COMMENT_UUID","saved":true}`.

`POST /functions/v1/request-attachments?action=completed-upload` accepts multipart
fields `reference`, `device_id`, `comment` and **one** `file`. Do not set multipart
Content-Type yourself; the browser/client adds the boundary. Success returns
`{"id":"ATTACHMENT_UUID","uploaded":true}`. The linked comment becomes visible
only after Storage has the file and the request is still eligible.

`POST /functions/v1/request-attachments?action=completed-list` accepts `reference`
and `device_id` JSON and returns `comments`. Each entry includes `id`, `comment`,
`created_at`, `attachment_id` (nullable) and `attachment_available`.
Existing reference-based Check Status also returns `completed_comments`,
`can_add_completed_comment`, `released`, `released_at`, `qr_eligible`, and
`qr_content`. Student approver-name visibility remains enforced by the server.

Existing `view` (student) and `staff-view` (authenticated staff) operations accept
the returned `attachment_id` and return a 60-second signed download URL. Never
construct a public Storage URL or accept a user-supplied file path.

Staff RPC calls use the acting staff member's Auth session:

```dart
final result = await supabase.rpc('verify_qr', params: {
  'p_reference': scannedReference,
});
```

It returns `valid`, `request_id`, `reference_code`, `student_name`, `status`,
`completed_at`, `approvers` (saved names/positions/dates/delegation), `released`,
`released_at`, `can_release`, `qr_content`, and `completed_comments`.
For an unknown/malformed reference it returns only false flags.
An already-released genuine clearance has `valid=true`, `released=true` and
`can_release=false`: show “Already released”. Never treat `valid` alone as release
permission. Encode **only `qr_content`**, the canonical reference, into a QR.
It contains no URL, student name, ID, dates or other personal information.

Request the emailed PIN with `request-approval-pin`, body
`{"request_id":"REQUEST_UUID","action":"release"}`; then call:

```dart
final result = await supabase.rpc('release_clearance_request', params: {
  'p_request_id': requestId,
  'p_claimant_name': claimantName,
  'p_id_checked': idWasChecked,
  'p_note': note,
  'p_pin': enteredPin,
});
```

Treat a returned `error` as failure. Wrong PINs return JSON rather than throwing so
the attempt counter commits. Never call this RPC as postgres/service role to test
staff permissions: use an actual staff session. ID checked records true/false;
this migration does not invent an additional mandatory-ID policy.

## Tests to run

1. Leave a step pending, then leave a hold open after all steps are approved.
   Final Confirm must fail in both cases; no QR content is available. Resolve the
   hold and final-confirm with a valid PIN: the QR becomes valid.
2. Verify a completed reference as Registrar and Admin. Check name, completion
   date and saved approvers. Try a malformed/old/unknown reference and an anonymous,
   signatory, inactive or recovery session: identity access must be denied.
3. Add a text-only completed comment, then a real JPG/PNG/PDF with a comment.
   Check the comments via `completed-list` and `verify_qr`. Open files as authorized
   staff via `staff-view`. Another request's reference and unrelated staff must fail.
4. Try a renamed executable, mismatched extension/signature, empty file, file over
   5 MB, and an eleventh file (including existing proof files). All must fail.
   Normal `upload` and `remove` must still fail after Completed.
5. Release using no PIN, a wrong PIN, an expired PIN and a used PIN: fail with
   default settings. A fresh valid release PIN succeeds exactly once. Two browser
   tabs releasing simultaneously must create one release/audit record only.
6. Verify again: show Already released, with no Release action. New completed
   comments/uploads must fail. An upload begun before release but finalized after
   it must not publish its comment. Existing comments/files remain readable.
7. Confirm audit entries exist for comments/uploads/views/release and preserve
   staff snapshots. Confirm no private comment, claimant document or filename is
   in notifications, lists or CSV. Turn student approver names off and confirm the
   reference response still omits names.
8. In a test project only, age completion past 180 days and run the existing
   cleanup worker. Storage files disappear, comments/audit remain, and URLs cannot
   be newly issued for deleted files. Test Storage/email delivery against the
   hosted test project; local database checks stub those services.

Local automated checks (isolated PostgreSQL must be running on port 55439):

```powershell
$env:PATH = 'C:/Program Files/PostgreSQL/18/bin;' + $env:PATH
python -u supabase/tests/run_schema_checks.py --port 55439
Push-Location supabase/functions
../../.dart_tool/deno-editor/deno.exe test --allow-env tests/attachments_test.ts
../../.dart_tool/deno-editor/deno.exe task check
Pop-Location
flutter analyze
```
