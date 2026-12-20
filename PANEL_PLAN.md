# Panel Recommendations: Step-by-Step Plan

How to use this file: do the phases in order. For each one, commit to Git, paste the prompt into
Codex with the model shown, run the app, test it, then commit again. Never start the next phase
until the current one works. AGENTS.md and DESIGN.md in your project must be the new versions.

## 1. What the panel asked for and where it goes

| Panel recommendation | What we build | Phase |
|---|---|---|
| Admin and signatories use the web (offices have computers), phone as backup | Web version of the same app, staff layouts first | 1, 10, 11 |
| Student request on a computer; mobile app kept | Responsive student screens plus the existing Android app | 1, 3B, 10 |
| Student verifies their email (EVSU or personal) with a code sent before submitting | Emailed one-time code for any valid email; the Registrar checks identity against records; "EVSU only" is a setting | 2, 3 |
| Reference number used to check status (Student ID and birthday are not secure) | Long random reference number, lookup by reference only, rate limited | 3 |
| QR on completion, downloadable, used to claim the papers | QR card, QR verification screen, release record | 8 |
| Terms: not to be given to anyone else | Terms and conditions with consent | 4 |
| Supporting documents, like a payment receipt | Private file uploads | 5 |
| Signatory notes ("pay at the cashier"), comments with days; no QR until resolved | Comments and holds that block completion | 6 |
| Notification when the receipt is uploaded | Bell and email to the signatory | 5 |
| Know who approved; resigned staff removed or reassigned | Approver name and position on every approval; deactivate and reassign | 7, 9 |
| Check authority, stop misuse of an account, PIN by email before approving | PIN verification and server-side authority checks, inactivity sign-out | 7 |
| Student can comment when completed; someone else claiming needs authorization and valid ID | Completed comment with attachment | 8 |
| Optional: photo at request so the face can be matched at claim | Not built now (optional, privacy-sensitive) | later |
| What documents are requested (TOR, certificate of grades) and the purpose | Documents requested and purpose fields | 4 |
| Admin panel; assign or remove; substitute when a head is absent | Setup area, delegation with dates | 9 |
| Legal basis for digital approval (a law and its IRR) | Notes for your paper, no code | section 6 |

## 2. Before you start

1. **Answer or ask the questions in section 3.** You can start Phases 1 and 2 without them.
2. **Fix email sending first.** The panel's student code and the staff PIN are emails sent to
   anyone, but Resend's test sender only reaches your own address. The cleanest fix is a cheap
   domain you own (a few dollars per year) verified in Resend. The fallback is Gmail SMTP with an
   app password (fine for testing and a defense demo, limited to a few hundred emails per day).
3. **Work in your test Supabase project,** with fake data. Do not put real student data in it.
4. **Replace AGENTS.md and DESIGN.md** in your project with the new files, and commit.
5. **Scope and price:** see section 7.

## 3. Questions to ask your clients

1. Student requests: website, app, or both? (The panel said computer for requests, and the app
   for students. We will support both.)
2. Students may use an EVSU or a personal email. Should the school later restrict it to EVSU emails only? (It is one setting.)
3. Which documents can be requested (TOR, Certificate of Grades, others) and what are the purposes?
4. Which holds and proofs do signatories need (unpaid balance, INC, library, others)?
5. Should the student see the approver's full name, or only the position?
6. Should every approval need a PIN, or one PIN for several approvals within a few minutes?
7. Who can delegate when a signatory is absent: only the Admin, or the heads themselves?
8. Who claims the papers, and does the Registrar check an ID? What is the exact terms text?
9. Is the student photo at request (face match) required, or only a recommendation?
10. Where will the website be hosted, and is there a school domain or email service to use?

## 4. The phases

### Phase 1: Make the app run on the web
Model: **GPT-6.1 Sol, High**
```
Read AGENTS.md (Platforms, Stack) and DESIGN.md. Enable the Flutter web platform for this
project and make the app build and run in Chrome with `flutter run -d chrome`. Find and fix
anything that does not work on web: dart:io usage, packages without web support (check each
one), push notification registration (skip it on web), haptics (no-op on web), the photo
picker and crop flow, QR display, and CSV export (use a browser download on web). Use
conditional imports or kIsWeb. Set up path URLs with a working refresh, per-page titles, the
EVSU favicon, and a not-found screen. The mobile app must keep working exactly as before. Don't
change the design yet. Run flutter analyze and `flutter build web`, then tell me what to test.
```
Test: sign in as Admin, Registrar, and a signatory in Chrome; refresh on a deep page and stay
signed in; request and check status as a student; confirm the Android app still runs.

### Phase 2: Email that can reach any address
Model: **GPT-6 Astra, High**
```
Read AGENTS.md (Stack, Email rules). Create ONE shared email-sending module for all Edge
Functions with a provider switch: EMAIL_PROVIDER=resend (RESEND_API_KEY) or
EMAIL_PROVIDER=smtp (SMTP_HOST, SMTP_PORT, SMTP_USER, SMTP_PASSWORD). The sender is
NOTIFICATION_FROM_EMAIL. It must be able to send to ANY recipient. Update the notification
worker and the login-alert function to use it. Add a small Admin-only test function that sends a
test email to an address I type. Never log secrets or full message bodies. Give me step-by-step
setup for (A) Resend with a verified domain and (B) Gmail SMTP with an app password as a
fallback, including its daily limits. Tell me how to test.
```
Test: send the test email to an address that is not your own and confirm it arrives.

### Phase 3A: Student email code and reference-number lookup (backend)
Model: **GPT-6 Astra, High**
```
Read AGENTS.md (Student identity and reference number). Implement:
1. app_settings key student_email_policy: 'any_verified' (default: any valid email that passes the
   code check, EVSU or personal) or 'evsu_only' (only domains in allowed_student_email_domains,
   default ["evsu.edu.ph"]). Normalize emails (trim, lowercase), block known disposable-email
   domains, and reject disallowed domains with a clear message when the policy is evsu_only.
2. Table student_email_verifications (email, code_hash (never the plain code), expires_at (10
   minutes), attempts, verified_at, token_hash, token_expires_at (30 minutes), created_at,
   ip_hash) with RLS that denies all direct access.
3. Public Edge Functions with CORS and rate limits: student-send-otp (6-digit code, 60 second
   cooldown, max 3 sends per email per hour, 10 per IP per hour) and student-verify-otp (max 5
   attempts per code; returns a single-use verification token bound to that email).
4. The request-submission function/RPC must REQUIRE a valid unused verification token and uses
   the verified email as the request email.
5. Reference number: 12 random characters from an unambiguous alphabet (no 0/O/1/I), displayed as
   EVSU-XXXX-XXXX-XXXX, unique, case-insensitive, generated in the database.
6. Status lookup by reference number ONLY. Remove the Student ID + birthdate lookup. Rate limit
   (5 failures per 15 minutes per IP/device) and return one generic error for every failure.
7. "Find my reference number": verify the email by code, then email the list of that student's
   references.
8. Birthdate is no longer collected or required (keep the column nullable for old rows).
9. Update the student status email templates so they mention the reference number instead of
   Student ID and birthdate.
Give me ONE SQL migration, the Edge Function code, and the deploy commands. Explain what to test.
```

### Phase 3B: Student screens
Model: **GPT-6.1 Sol, Medium**
```
Read AGENTS.md (Student identity and reference number) and DESIGN.md. Update the student
screens: on the request form the email field gets a "Send code" step that opens the OtpField (six
boxes, resend countdown, errors), and Submit stays disabled until the email is verified; show
the new reference number after submitting with a copy button. Replace Check Status with a single
reference-number field (accept it with or without dashes and in any case). Add a "Find my
reference number" flow (email, code, then a confirmation message). Remove the birthdate field
everywhere. Use friendly generic errors. Use only the theme and shared widgets, keep other
behavior unchanged, and run flutter analyze. Tell me what to test.
```
Test: request with an invalid email (rejected) and, with the policy set to evsu_only, a Gmail address (rejected), wrong code 5 times (blocked), right code (works),
check status with the reference number, enter a wrong reference six times (generic message).

### Phase 4A: Documents requested, purpose, and terms (backend)
Model: **GPT-6 Astra, High**
```
Read AGENTS.md (Documents requested and purpose, Student identity: terms). Some of this may
already exist (for example a purpose field). Inspect first and extend instead of duplicating.
Add: document_types (label, sort_order, is_active) and clearance_purposes (label, sort_order,
is_active, requires_other_text), both Admin-editable with RLS (anyone can read active rows for
the form, only the Admin edits), seeded with placeholders I will replace; request_documents
(request_id, document_type_id); purpose_id and purpose_other_text on clearance_requests; and
versioned terms and privacy texts in app_settings with the accepted version and time stored on the
request. The submit function must require at least one document, a valid purpose, and the consent.
Return these values in staff views and the reference lookup. Make sure none of it appears in
email, push, or bell text. ONE SQL migration plus any function changes, and tell me what to test.
```

### Phase 4B: Screens
Model: **GPT-6.1 Sol, Medium**
```
Read AGENTS.md and DESIGN.md. Add to the request form: a multi-select "Documents requested", a
required "Purpose" (AppSelectField with an Other box), and the TermsConsentRow beside the privacy
consent (terms open in a bottom sheet or dialog). Show documents and purpose in staff request
details, on Check Status, and as CSV columns. Add Admin screens under Setup to edit document types,
purposes, and the terms and privacy text (versioned, with a confirm dialog). Use only the theme
and shared widgets, keep other behavior unchanged, and run flutter analyze. Tell me what to test.
```

### Phase 5A: Supporting documents (backend)
Model: **GPT-6 Astra, High**
```
Read AGENTS.md (Supporting documents). Implement: a private Storage bucket request-attachments;
JPG, PNG, or PDF only, max 5 MB each, max 10 files per request, validated on the server by file
signature as well as extension, random file names, never public. Students have no account, so
uploads go through an Edge Function authorized by the reference number (rate limited, CORS) that
stores the file and a request_attachments row (request_id, uploader_kind, file_path,
original_name, size, created_at). Staff on the request's flow, the Registrar, and the Admin view
files only through short-lived signed URLs created by a secure RPC or Edge Function. Students
can list and remove their own files until the request is Completed. When a student uploads to a
request with an open hold or at a signatory's step, create an in-app notification and a generic
email to that signatory ("A student uploaded a proof. Open the system to view it") that never
includes file names. Add storage policies, audit-log entries, and a pg_cron job that deletes files
180 days after Completed. ONE SQL migration plus the Edge Function code and deploy commands, and
tell me what to test.
```

### Phase 5B: Screens
Model: **GPT-6.1 Sol, Medium**
```
Read AGENTS.md (Supporting documents) and DESIGN.md. Add the FileUploadTile to the student's Check
Status screen (an "Add proof" area with progress, remove, and error states; the browser file
picker must work on web), and an "Attachments" section on staff request details with previews
(images open in a viewer, PDFs open in a new tab or viewer). Show nothing about attachments in
lists. Use only the theme and shared widgets, keep other behavior unchanged, and run flutter
analyze. Tell me what to test.
```
Test: upload a JPG, a PDF, a 6 MB file (rejected), and a .exe renamed to .jpg (rejected); confirm the
signatory gets a bell notification with no file name; confirm a staff member who is not on the flow
cannot open the file.

### Phase 6A: Comments and holds (backend)
Model: **GPT-6 Astra, High**
```
Read AGENTS.md (Comments and holds). Some of this may already exist (deficiencies/INC). Inspect
first and extend or replace it instead of duplicating. Add request_comments (request_id,
step_id nullable, author, body, created_at) and request_holds (request_id, comment_id, type_id,
subject_code, subject_title, term_received, days_to_comply nullable, due_at computed, requires_proof,
created_by, resolved_at, resolved_by, resolution_note) with an Admin-editable hold_types table.
Secure RPCs: add a comment, add a hold, resolve a hold (only the creator, the Registrar, or the
Admin), and approve a step while leaving holds open. The rule: a request cannot become Completed
and no QR can be issued while any hold is open. Students (via the reference lookup) see comments
and holds with days left. Notification text never includes comment or hold details ("A signatory
added a note. Open the system to view it"). Audit-log everything. ONE SQL migration and tell me
what to test.
```

### Phase 6B: Screens
Model: **GPT-6.1 Sol, Medium**
```
Read AGENTS.md (Comments and holds) and DESIGN.md. On the signatory and Registrar request
detail, add "Add comment" and "Add hold" (bottom sheet or dialog: hold type, details, days to
comply, require proof; INC has subject code and title and the semester and school year pickers),
list comments and holds with CommentRow and HoldBanner, and "Mark resolved" with a note. Add an
"Approve with hold" path in the approval flow. On the student's Check Status screen show comments
and holds with days left. Use only the theme and shared widgets, keep other behavior unchanged,
and run flutter analyze. Tell me what to test.
```
Test: approve with a hold open and confirm the final Registrar confirmation is blocked; resolve it
and confirm completion works; confirm no email or bell text shows the comment.

### Phase 7A: PIN verification and accountability (backend)
Model: **GPT-6 Astra, High**
```
Read AGENTS.md (Approval security and accountability). Implement: table approval_pins (profile_id,
request_id, action, code_hash (never the plain PIN), expires_at (10 minutes), attempts, used_at,
created_at) with RLS that denies direct access; an Edge Function that emails a 6-digit PIN to the
acting staff member (60 second cooldown, max 5 attempts, single use, bound to user + request +
action); and update the Verify, Approve, Final Confirm, and Release RPCs to require a valid PIN
(Reject does not). Read app_settings approval_pin_required (default true) and
approval_pin_grace_minutes (default 0). The server must also check role, position authority,
request status, step order, and delegation validity for every action. Store a snapshot of the
approver's name and position (and who they acted for) on every approval and audit-log entry.
Add an inactivity timeout setting (default 30 minutes) used by the web app. Give me ONE SQL
migration, the Edge Function code, deploy commands, and what to test.
```

### Phase 7B: Screens
Model: **GPT-6.1 Sol, High**
```
Read AGENTS.md (Approval security) and DESIGN.md. Build the ApprovalPinSheet and use it for
Verify, Approve, Final Confirm, and Release (send the PIN when the sheet opens, handle expiry,
wrong PIN, resend, and too many attempts). Show ApproverLine ("Approved by Name, Position - date")
on request details and the student's timeline (respect show_approver_names_to_students). Add the
inactivity sign-out on web with a warning one minute before. Use only the theme and shared widgets,
keep other behavior unchanged, and run flutter analyze. Tell me what to test.
```
Test: approve without the PIN (refused), wrong PIN 5 times (locked), expired PIN, a user whose position is
not on the flow trying to approve (refused by the server), leave the web app idle until it signs out.

### Phase 8A: Completion, QR, and release (backend)
Model: **GPT-6 Astra, High**
```
Read AGENTS.md (QR, completion, and claiming). Implement: the Completed rule (all steps approved, no
open hold); a releases table (request_id, released_by, claimant_name, id_checked, note,
released_at); a completed_comments table (request_id, comment, attachment_path nullable,
created_at) so the student can add a comment and an authorization-letter/valid-ID attachment after
Completed (through the reference-number-authorized upload function); a staff-only
verify_qr(reference) RPC that returns validity, student name, status, completion date, approvers,
and released status; and a release RPC that requires the PIN, rejects a second release, and
audit-logs. The QR content is the reference number only. ONE SQL migration plus function code and
what to test.
```

### Phase 8B: Screens
Model: **GPT-6.1 Sol, Medium**
```
Read AGENTS.md (QR, completion, and claiming) and DESIGN.md. Build: the QrCard on the student's
Completed screen with a Download QR button (save or share on mobile, file download on web), the
terms notice, and a "Someone else will claim" comment form with attachment; and for Registrar
and Admin a "Verify QR" screen (camera scan where the platform supports it, plus manual reference
entry that always works) showing QrVerifyResult, the student's completed comment and attachment,
and a Release action (ApprovalPinSheet, claimant name, ID checked toggle, note). Use only the
theme and shared widgets, keep other behavior unchanged, and run flutter analyze. Tell me what
to test.
```
Test: finish a request with a hold open (no QR), resolve it, complete it, download the QR, verify it as
Registrar, release it, scan it again (already released), try a fake reference (not valid).

### Phase 9A: Delegation and admin settings (backend)
Model: **GPT-6 Astra, High**
```
Read AGENTS.md (Delegation and administration, Setup). Implement a delegations table (position_id,
delegator_profile_id, delegate_profile_id, starts_at, ends_at, created_by, revoked_at) with RLS;
RPCs for the Admin (and a signatory for their own position when app_settings allow_self_delegation
is on) to create and revoke delegations; and make every approval RPC accept the delegate during the
active window only, storing "acting for" in the approval and audit log. Show delegated queues to the
delegate, send the PIN to the delegate, and expire delegations automatically. Also make sure
deactivating a staff member keeps their name on past approvals and that the Admin can reassign the
position and see requests currently waiting on a deactivated account. Seed the app_settings keys
used in AGENTS.md (approval_pin_required, approval_pin_grace_minutes, show_approver_names_to_students,
allow_self_delegation, inactivity timeout). ONE SQL migration and what to test.
```

### Phase 9B: Setup screens
Model: **GPT-6.1 Sol, Medium**
```
Read AGENTS.md (Role navigation, Setup) and DESIGN.md. Build the Admin "Setup" area with screens
for Positions and step order (view and reassign), Delegations (create with a staff picker and
start and end dates, revoke, "Acting for" badges), Purposes, Document types, Hold types, Terms and
privacy text, Allowed email domains, and Settings (PIN requirement and grace minutes, inactivity
timeout, show approver names to students, allow self-delegation). Rename the Admin Positions tab to
Setup. Every change gets a confirm dialog and an audit-log entry. Use only the theme and shared
widgets, keep other behavior unchanged, and run flutter analyze. Tell me what to test.
```
Test: delegate a position for tomorrow only and confirm the delegate cannot approve today; delegate for today and
confirm they can, with "acting for" shown; revoke it and confirm they can't.

### Phase 10: Desktop layouts for the web
Model: **GPT-6.1 Sol, High**
```
Read DESIGN.md section 10 and AGENTS.md (Platforms, Role navigation). The Admin, Registrar, and
Signatory web experience is the priority. Make every screen responsive using the compact, medium,
and expanded size classes. Build AdaptiveShell, SideNavRail, AppDataTable, MasterDetailLayout, and
AppDialogOrPanel and use them: a centered max-560 column for student screens, a side navigation panel
replacing the bottom nav on expanded, table lists, master-detail for the Registrar queues and the
Requests tab, dialogs or side panels instead of bottom sheets, popover menus for AppSelectField, a
grid for Analytics and Setup, hover and keyboard focus states, and Enter/Esc keyboard behavior.
Include all the new screens (PIN sheet, attachments, holds, Verify QR, delegations). Phone layouts
must stay unchanged. Check there is no horizontal scrolling from 360 to 1920 wide. Run flutter
analyze and tell me what to test.
```
Test: Chrome and Edge at 1366 and 1920 wide, a tablet width, and phone width; do a full request from start to
Released on the web.

### Phase 11: Hosting and security
Model: **GPT-6 Astra, High**
```
Read AGENTS.md (Stack, Rules). Prepare the web app for hosting: 1) CORS headers on every Edge
Function called from the browser (including create-staff, password reset, student OTP, uploads),
limited to the allowed site origins, with preflight handled; 2) list the Supabase Auth Site URL and
Redirect URLs I must set for the web address and make sure invite and password reset links work in a
browser; 3) confirm no secret is bundled in the web build (including any .env asset) and that no
service role key is anywhere in the repo; 4) add rate limiting and basic bot protection (honeypot
field, per-IP limits) to the public student endpoints; 5) add the security headers you recommend;
6) give me step-by-step instructions to host the build free on Cloudflare Pages with
single-page-app fallback routing. Don't change unrelated behavior. Run flutter analyze and tell me
what to test.
```

### Phase 12: Final review
Model: **GPT-6 Astra, Extra high**
```
Read AGENTS.md and DESIGN.md. Review the whole system for bugs, security holes, and confusing
screens, especially RLS, Storage policies, Edge Functions, rate limits, the PIN flow, the QR
verification, delegation, and anything that could expose a student's data or let someone approve
without authority. Test every flow end to end: student email code -> submit -> reference status ->
Registrar verify (PIN) -> signatories with comments, a hold, and an uploaded proof -> resolve the
hold -> final confirm -> QR -> verify -> release, plus rejection and resubmission, void, a deactivated
staff account, and delegation. List anything still missing from AGENTS.md and fix what you can.
Give me a test script I can show the panel.
```

## 5. Working rules and what to do when stuck

- One phase at a time. Commit before and after.
- If Codex shows an error: paste the exact text with `Fix this and explain what went wrong simply.`
- If it goes off track: `Stop. Revert to the last commit and only do [X].`
- If a Supabase migration fails, paste the error without keys or emails. Do not edit the database by hand
  to "make it work".
- Never paste passwords, keys, or student data into Codex or into chat.
- When the clients change a requirement, update AGENTS.md first, then tell Codex to read it and adjust.

## 6. Notes for your capstone paper (no code)

- The panel mentioned a law and its implementing rules about digital approval. This is probably the
  Electronic Commerce Act (RA 8792) and its IRR, and the Data Privacy Act (RA 10173) also applies to
  the student data. Ask your adviser which provisions to cite. This is not legal advice.
- Describe the security features: EVSU email verification, reference-number lookup with rate limits,
  PIN-verified approvals, accountable approver records, audit logs, private file storage, and holds that
  block completion.
- Prepare a short demo script: request, hold, receipt upload, approval with PIN, QR, release.

## 7. Scope and price

The mobile app price you agreed on did not include this list. These phases are a lot of extra work,
roughly 80 to 150 hours with testing by my estimate, so track your own hours. Treat it as a separate
paid phase with its own written scope, and decide with the clients what must exist for the defense
(I would say Phases 1 to 3, 5 to 8, and 11) and what can be a recommendation for later (delegation
screens, the student photo, camera QR scanning). Never absorb it into the old price.