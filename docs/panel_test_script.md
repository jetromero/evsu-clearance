# Panel demonstration and acceptance script

**System:** EVSU Ormoc Student Clearance. **Prepared:** December 26, 2026.
Use synthetic students and a staging project. This is a repeatable script, not a
claim that every live test below has already passed. Automated results and open
issues are in the [audit report](system_audit_2026_12_26.md).

## Before the demonstration

Prepare an Admin, a Registrar, one account for every office in the chosen flow,
and one spare signatory as delegate. Finish each account's first-password setup.
Use separate browser profiles/windows for each actor; the student is signed out.
Have access to their test inboxes. Do not display passwords, PINs or real IDs to
the audience. Use a clearly labelled synthetic PDF receipt and synthetic ID/letter.

Apply migrations through 032 and deploy the current functions/app. Configure an
open term, programs, document types, purposes, hold types, versioned terms/privacy
and allowed origins. Set PIN required **on**, grace **0**, self-delegation **off**.
Check the email provider with the Admin email test screen. Confirm the notification
worker and scheduled jobs are installed. Allow at least 60 seconds between PIN
requests for the same staff account; final confirmation and release share that
account's send cooldown. Plan multiple student inboxes because each is limited to
three sends/hour and an IP to ten/hour. Do not disable limits for the demonstration.

To open the local website against your configured staging project:

```powershell
flutter run -d chrome --web-port=7357 --dart-define-from-file=env/web.json
```

Record: site/build ______, project ______, tester ______, date ______.
Record each test's result as **Pass / Fail / Not run**, plus the reference and a
brief observation. Store references and screenshots privately.

## Main demonstration: Graduating student

Suggested opening: “The student has no account. Email proves control of the
address; the Registrar checks identity against school records. The server enforces
the office order and requires a code sent to the acting staff member.”

| Step | Actor and action | Expected result |
| --- | --- | --- |
| 1 | Student opens Request clearance. Select Graduating, enter a unique synthetic Student ID/name, program, term and test email. | No birthdate or student password. Documents and purpose are required. Terms/privacy text is readable and consent is required. |
| 2 | Request email code. Try one incorrect code, then the received code. | Incorrect code does not verify. Correct code verifies that address. Editing the address requires verification again. Resend is unavailable for 60 seconds. |
| 3 | Select TOR or a configured document and a purpose; accept consent and submit once. | A receipt displays `EVSU-XXXX-XXXX-XXXX`. Copy works. A generic submission email arrives. Repeated clicks do not create another request. |
| 4 | Open Check status; paste the reference in lowercase. Refresh. | Same request and current timeline appear. Student ID/birthdate are not lookup credentials. No QR yet. |
| 5 | Registrar opens Verify, searches the reference and checks the synthetic student's school record. Click Verify, cancel once, then confirm. | Cancel makes no change. Confirmation requests a PIN sent to the Registrar. A wrong PIN leaves Submitted; the correct PIN advances to the first office. |
| 6 | First signatory opens Pending and the request. Add “Please settle the test balance.” Add an Unpaid balance hold, seven days, proof required. | Student sees the note, hold and due information. Email/bell text says to open the system; it does not reveal the balance, note or file. |
| 7 | Student uploads the synthetic PDF receipt from Check status. Refresh both actors. | Private proof appears. Current office/hold creator and Registrar receive generic proof notices. Authorized staff can open it through a temporary link. |
| 8 | First office approves with its PIN while leaving the hold open. | Approval records name, position and date. The request advances; the hold stays open. The next office gets the queue item. |
| 9 | Each remaining office adds a short test comment and approves using its own emailed PIN. Try opening a later office before its turn. | Only the current office may approve. Order: SASO, Librarian, Accountant, Department Head, Campus Director, SCO, NGP, Alumni Coordinator. Server-saved flow governs the order. |
| 10 | Registrar opens Confirm while the hold is unresolved and attempts confirmation. | Completion is blocked with an understandable hold message. Student has no QR. No success audit or completion email is created. |
| 11 | Registrar or Admin opens the hold, inspects the proof and resolves with “Synthetic payment receipt checked.” | Hold shows resolution and note. No automatic completion: Registrar still has to confirm. Creator's later History access is an open UI limitation in the audit report. |
| 12 | Registrar confirms, confirms the dialog, and enters a new confirmation PIN. | Completed, completion date and approver history appear. Exactly one completion is recorded. Student can download the QR PNG. |
| 13 | Student downloads the QR. Use a local QR reader to inspect its payload. | Payload is the reference only; no name, email, Student ID, document request or hold details. Treat the reference as private. |
| 14 | Student adds a completed-request comment that another person will claim, with a synthetic authorization letter and ID image. | Registrar can read it inside the request/claim screen. Notifications contain no letter/ID details. Normal supporting-file removal is no longer offered after completion. |
| 15 | Registrar opens Verify QR; scan if available, then also type the reference. | Valid, correct student, completion date and approvers. The authorization material is available for review. Signatory/anonymous users cannot open the private verification result. |
| 16 | Registrar clicks Release, fills claimant name, records whether ID was checked, adds an optional note, confirms, enters a release PIN. | One release is recorded with actor/time/claimant. Rechecking QR says Already released and offers no second release. Student/archive show Released. |

Suggested closing: “An approval code alone cannot authorize the wrong office, an
inactive account or an expired delegate. The final QR is issued only after every
office approves and every hold is resolved; claiming is separately recorded.”

## Rejection and resubmission

Use fresh synthetic requests. Reverify the original student's email for every
resubmission; do not reuse the first submission token.

| Case | Action | Expected result |
| --- | --- | --- |
| Registrar verification | Reject a Submitted request. Try blank remarks, cancel once, then give a reason and confirm. | Blank remarks blocked; cancellation saves nothing; rejection needs no PIN. Student sees the reason inside Check status, not in email text. |
| Resubmit verification | Correct permitted details and resubmit with a fresh email code. | Same reference; returns to Registrar verification. No duplicate active request. |
| Signatory rejection | Verify; approve office 1; have office 2 reject with remarks. Student corrects and resubmits. | Office 1's approval stays. Office 2 is pending again; later offices cannot skip it. Rejected snapshot remains in history, not as a current approval. |
| Final rejection | Finish every office; Registrar rejects at Confirm, then student resubmits with fresh verification. | Returns to final confirmation; earlier approvals survive. No QR until successful confirmation with no holds. |
| Unverified resubmission | Attempt a stale/reused verification token through the developer test harness. | Denied; reference and Student ID alone do not authorize resubmission. |

## Void, inactive accounts and delegation

| Case | Action | Expected result |
| --- | --- | --- |
| Void | Admin/Registrar opens request actions → Void request. Try blank reason and cancel before confirming a real reason. | Blank blocked, cancellation unchanged. Confirmed request says Voided, leaves work queues/default analytics, appears under Voided, and retains history. |
| Void an issued QR | Void a completed test request, then verify its old QR. Repeat with a previously released test request. | Not valid in both cases. Historical completion/release remains visible but cannot make it valid again. |
| Void authority/staleness | Signatory attempts the RPC; also try voiding from a stale window after another actor changes the request. | Server denies signatory and stale actions. Refresh before another attempt. A new request for the voided Student ID/term is allowed. |
| Deactivate after PIN | Signatory opens a pending request and receives a PIN. Admin deactivates that account. Use the already-open window to submit it. | No approval. Existing session cannot fetch private requests/proofs or new signed URLs. The account is retained; prior approver names remain. |
| Position handover | Admin reassigns the office to an active, password-complete replacement. | Replacement sees the correct queue after refresh. Previous approvals retain their original names. |
| Delegate | Admin creates a current temporary delegation from the office owner to the spare signatory. | Delegate sees “Acting for …”, receives its own PIN and notices, and can approve only the borrowed office's correct request/department. History names delegate and represented owner/office. |
| End delegation | Issue a delegate PIN, then revoke the delegation; repeat with a short window that expires before approval. | Old screen/PIN does not retain authority. Expired/revoked work leaves the delegate's queue on refresh. |
| Invalid delegation | Try an overlapping window, inactive party, wrong office owner or Registrar powers. Leave self-delegation disabled. | Server rejects each invalid grant. Re-activating a formerly deactivated account does not revive revoked delegations. |

## Other student routes and layouts

Repeat the main sequence with shorter comments/proofs for Alumni, Shiftee,
Transferee and the currently supported Returnee route. Verify the configured
counts/order: Alumni three steps (Accountant, Alumni Coordinator, Department Head);
undergraduate six (SASO, Librarian, Accountant, SSG, Department Head, Campus Director).
Shiftee/Transferee require a reason; Other requires text; Shiftee requires a
different destination program. Regular non-graduating FHE shows “Clearance not
required” and creates no request. Returnee scope and Alumni order still need school sign-off.

Check desktop rail/detail layout and a 320–360px phone viewport at 1.3× text size.
Exercise browser Back, Forward and Refresh after login; close/reopen a detail;
cancel unsaved edits; double-click busy buttons; disconnect/reconnect and use Retry.
Logout must return Home and clear the previous account's private screens. Password
recovery must open in the browser and must not authorize approval before completion.
Check the inactivity warning/sign-out using a short staging setting, then restore 30 minutes.

## Private technical acceptance, after the presentation

Use the automated suites in the audit report plus these staging checks. Perform
deliberate invalid-input/limit tests on separate fixtures so they do not block the
panel's happy path. Do not print student data, tokens or keys in logs/screenshots.

| Boundary | Expected observation |
| --- | --- |
| OTP | Five wrong attempts lock that code; 10-minute expiry; 60-second resend cooldown; three sends/email/hour; ten/IP/hour; verified submit token single-use and expires in 30 minutes. |
| Lookup | Five failures/device or IP in 15 minutes lead to the same generic response. Changing a device ID must not defeat the IP limit. A malformed, unknown and blocked reference must not reveal which record exists. |
| IP ingress | From the same staging client, change caller-supplied forwarding/Cloudflare headers; effective rate-limit identity must remain the managed client IP. If spoofable, block launch and correct ingress trust. Test behind the real hosting path. |
| PIN | Five wrong attempts lock a PIN; expiry and resend enforced; wrong request/action/account/session fails. Cancellation, out-of-order action, open hold or missing authority never becomes a success. |
| Storage | Reject executable/text renamed `.pdf`, unsupported type, over 5 MB, and an eleventh file. Wrong reference/other department/inactive staff cannot obtain private file access. Direct public bucket URLs fail; signed URLs expire after 60 seconds. |
| Claim upload | Only a completed, unreleased, valid request accepts authorization material. Release during an upload must not leave a usable unfinalized claim attachment. |
| Permissions | Anonymous clients cannot read private tables; staff cannot update approval rows, alter PIN settings or approve another department. Registrar cannot create staff. Recovery/first-login/inactive sessions cannot act. |
| Concurrency | Two windows approving the same step or releasing the same request create one decision/release. Repeat after a deliberately interrupted response and refresh. |
| Notifications | One event's retries do not duplicate queued notices. Student emails have reference/status/next step/footer, no sensitive note/hold/file/rejection text. Delegate receives the step/proof/reminder notice. Check real mail, bell, Realtime and mobile push separately. |
| Analytics/export | Admin/Registrar only; term/program/reasons/destination results match synthetic survey rows. Voided rows excluded by default. CSV includes requested documents/purpose but no comments/holds/attachments. Formula-looking synthetic names export as text. |
| Scheduled retention | Observe worker/cron logs using synthetic old records: completed attachments removed after 180 days, notifications after 90 days, OTP rows after one day and PIN rows after two days. Do not age real records for testing. |
| Release build | Run the targeted secret scan; verify history fallback, approved origins, HTTPS, reset redirect and refresh on deployed routes. Camera/PNG downloads and Android push need real device tests. |

Acceptance record: result ______; evidence ______; open issues ______;
school representative ______; tester ______. Any Not run item stays outstanding.
