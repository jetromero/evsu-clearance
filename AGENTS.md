# EVSU Ormoc Student Clearance Management System

## Project
Flutter + Supabase system, one codebase. WEB-FIRST for Admin, Registrar, and Signatories
(their offices use computers; phones are also supported for when they are away from the
office). Students can use the responsive website or the Android app.
The user is a non-programmer. Explain what you did in simple terms after each task, keep code
simple and well-commented, and tell me exactly what to run to test it.
**Before building or changing ANY screen or widget, read DESIGN.md and follow it.**
This file covers what the system does; DESIGN.md covers how it looks.

## Stack
- Flutter (Dart) for web and Android, Riverpod, go_router, fl_chart, google_fonts
- Supabase: Postgres, Auth (staff only), Row Level Security, Edge Functions, pg_cron,
  Storage, Realtime
- Email goes through one shared module with a provider switch (Resend or SMTP, chosen by
  secrets) that can deliver to ANY address. Firebase Cloud Messaging push on mobile only.
  NO SMS.
- The web build contains no secrets (only the Supabase URL and anon key). Edge Functions that
  the browser calls return proper CORS headers limited to the allowed site origins.

## Roles
1. Student: NO account or password. Proves control of their email (EVSU or personal) with a
   one-time code sent to it BEFORE a request can be submitted; the Registrar then verifies the
   student's identity against school records. Checks status with the reference number only.
2. Staff/Signatory: NO self sign-up. The Admin creates their account (name, email, position,
   department). They receive an invite/temp password and must set a new password on first
   login. Email + password. Every approval needs a PIN (see Approval security).
3. Registrar: verifies each request is genuine BEFORE it goes to signatories, gives final
   confirmation, verifies QR codes, and records release/claim. Does not manage staff accounts.
   Release is Registrar-only and requires a PIN. An active, explicitly assigned Registrar
   release delegate counts as the Registrar for this action.
4. Admin: admin panel (Setup) for staff accounts, positions and step order, delegations,
   purposes, document types, hold types, terms and privacy text, email domains, and settings.
   Created manually in Supabase. Account creation runs in an Edge Function using the service
   role key, NEVER in the client app.
   Verify QR is read-only for Admin. Admin must never issue a Release PIN or record Release.

## Request lifecycle
Student verifies email (code) -> Submitted -> Registrar Verified -> signatories in order
(each can approve, approve with a hold, or reject) -> Registrar Final Confirmation ->
Completed (only when NO hold is open; QR issued) -> Released (claimed).
Any signatory or the Registrar can Reject with remarks. A request can be Voided (see
Removing data).

## Student types and required signatory order
Steps must be configurable in database tables, NOT hardcoded.
In flows that include both, Department Head comes immediately before Campus Director.
The Alumni flow has no Campus Director step (to be confirmed with the school).
A. Graduating (the last three always come last):
   1. Head/SASO  2. Librarian Designate  3. Accountant Designate
   4. Department Head  5. Campus Director
   Then: 6. SCO President  7. NGP Coordinator  8. EVSU-OC Alumni Coordinator
B. Undergrad (Transferee / Returnee / Shiftee):
   Head/SASO, Librarian Designate, Accountant Designate, SSG President,
   Department Head, Campus Director
C. Graduated/Alumni:
   Accountant Designate, EVSU Alumni Coordinator, Department Head

## Platforms
- Admin, Registrar, and Signatories: web is primary (desktop layout per DESIGN.md section 10);
  the phone layout stays supported.
- Students: responsive website or Android app. A student request may be made from a computer.
- Push notifications exist on mobile only. Email and the in-app bell work everywhere.
- Browser back, forward, and refresh work, with the session restored after a refresh.

## Student identity and reference number
- Students may use an EVSU email or a personal email. app_settings student_email_policy is
  'any_verified' (default: any valid email that passes the code check) or 'evsu_only' (only
  domains in allowed_student_email_domains, default evsu.edu.ph). The Admin can switch it in
  Setup. Trim and lowercase emails and block known disposable-email domains.
- Because personal emails are allowed, the Registrar's check against school records is the
  identity gate. Keep the per-email and per-IP limits and a honeypot field on the public form.
- Before submitting, the student enters a 6-digit code emailed to that address. Rules: store
  only a hash of the code, expires in 10 minutes, 5 attempts per code, 60 second resend
  cooldown, max 3 sends per email per hour and 10 per IP per hour. A successful check returns
  a single-use verification token (valid 30 minutes) that the submit function requires; the
  request email is the verified email.
- Reference number: 12 random characters from an unambiguous alphabet (no 0/O/1/I), shown
  as EVSU-XXXX-XXXX-XXXX, unique, case-insensitive, generated in the database. It is shown
  after submitting (with a copy button) and in emails.
- Status lookup uses the reference number ONLY. There is NO Student ID + birthdate lookup.
  Lookups are rate limited (5 failures per 15 minutes per device/IP) and every failure returns
  the same generic message.
- "Find my reference number": the student verifies their EVSU email with a code and the
  system emails the list of their references.
- Birthdate is no longer collected (keep the old column nullable for older rows).
- Terms and conditions: the request form shows terms (Admin-editable, versioned) including
  that the QR and clearance cannot be given to anyone else, plus the data privacy notice.
  A required consent checkbox stores the terms version and time on the request.

## Student features
- Request on web or app, no account. Fields: student status, Student ID, full name, verified
  email (EVSU or personal), program, academic term, documents requested (multi-select), purpose (dropdown
  with Other), exit survey for Shiftees and Transferees, terms and privacy consent.
- Mandatory exit survey for Shiftees and Transferees: dropdown of reasons (Financial
  Difficulties, Academic/Course Difficulty, Personal/Relocation Reasons, Other). Choosing
  "Other" reveals a text field. Shiftees also pick the destination course/department.
- Check status by reference number: timeline of steps, each approved step shows the approver
  (name and position, controlled by app_settings show_approver_names_to_students, default
  true), staff comments and holds with days left, and an upload area for proof.
- Supporting documents: the student can add photos/PDFs (for example a payment receipt) and
  can remove their own files until the request is Completed.
- Completed: the student can download the QR (PNG) and sees reference, completion date, and
  the non-transferable notice. They can add a comment with an attachment (authorization letter
  and valid ID image) in case someone else will claim.
- Rejected requests show the reason and can be resubmitted; the request resumes at the step
  that rejected it. Only one active request per student per academic term.
- Regular non-graduating FHE-covered students see "Clearance not required".
- Optional later: a student photo at request time, so the Registrar can compare faces at
  claim. Not built yet.

## Documents requested and purpose
- "Documents requested" (multi-select from an Admin-editable list such as TOR and Certificate
  of Grades; real list from the clients) and "Purpose" (Admin-editable dropdown plus Other with
  typed text). Both are required for new requests, shown to staff and on Check Status, and
  included in CSV exports. Neither appears in emails, push, or notification text.

## Staff features
- Login (email + password), forced password change on first login, forgot password,
  login alert email on every sign-in, auto sign-out after 30
  minutes of inactivity on web (app_settings, adjustable).
- Password reset and invite links must work from ANY browser or device using token hashes
  with verifyOtp, never the same-browser PKCE flow. Include a 6-digit code in the email as
  a backup that can be entered on Forgot password. Links and codes expire and are single-use.
  Never tell users to open the email on the same device or browser.
- Build public links from ONE configured PUBLIC_SITE_URL per environment (staging or
  production), never a hardcoded address. Keep Supabase Auth Site URL, Redirect URLs,
  email templates and Edge Function configuration aligned with that value.
- Only Admin can change a staff member's email, through an Edge Function using the service
  role key. Require confirmation, normalize the address, enforce allowed_staff_email_domains
  on the server, and update Auth and profiles.email together. Notify the OLD address,
  force a new sign-in, and audit-log the change. Staff cannot change their own email.
- Dashboard of pending requests for their position (only when it is their turn), search and
  filters, request detail with the student's details, documents requested, purpose, timeline,
  comments, holds, and attachments.
- Approve, approve with a hold, or reject (remarks required).
- Notifications: in-app bell and email everywhere, push on mobile.

## Approval security (PIN) and accountability
- Verify (Registrar), Approve (signatory), Final Confirm, and Release each require a one-time
  PIN emailed to the acting staff member: 6 digits, stored hashed, valid 10 minutes, 5
  attempts, single use, bound to that user + request + action, 60 second resend cooldown.
  The cooldown is per acting staff member across all four actions, including Confirm then
  Release. A failed email must show "We couldn't send the PIN. Try again." and keep
  the action disabled. Store the safe failure reason in Admin-only approval_pin_diagnostics.
  Reject needs remarks and a confirm dialog but no PIN.
- app_settings: approval_pin_required (default true) and approval_pin_grace_minutes (default
  0 = PIN for every approval).
- The server checks role and position authority, request status, step order, and delegation
  validity for every action. The UI is never the only protection.
- Every approval stores a snapshot of the approver's name and position and who they acted for.
  Show "Approved by Name, Position - date" in the record. Audit-log who, what, when, remarks.
  History keeps names even after an account is deactivated.

## Comments and holds
- A signatory can add notes/comments to a request at any time (for example "Pay at the cashier
  so this can be approved"). Comments are visible to the student and staff on the flow.
- A comment can be a Hold: an unresolved issue with a type (Admin-editable: Unpaid balance, INC,
  Unreturned library item, Missing requirement, Other), optional days to comply (due date
  computed), and optional required proof. INC holds have subject code and title, term received
  (semester + school year pickers), and remarks.
- A signatory may approve their step while leaving a hold open. The request cannot become
  Completed, and no QR is issued, until every hold is resolved. The signatory who created it
  (or the Registrar/Admin) resolves it with a note.
- Add "academic standing information" to the data privacy notice.
- Email, push, and bell text never include comment, hold, or attachment details; they say
  "A signatory added a note. Open the system to view it."

## Supporting documents
- Private Storage bucket. JPG, PNG, or PDF only, max 5 MB each, max 10 files per request,
  validated on the server (file signature, not only extension), random file names, never public.
- Students have no account, so uploads go through an Edge Function authorized by the reference
  number (rate limited, CORS). Staff on the request's flow, the Registrar, and the Admin view
  files through short-lived signed URLs. Never shown in lists or exports.
- When a student uploads a file to a request with an open hold or at a signatory's step, notify
  that signatory (bell + generic email). Delete files 180 days after Completed (pg_cron).

## QR, completion, and claiming
- When the Registrar final-confirms and no hold is open the request becomes Completed and a QR
  is available (encodes the reference number only; nothing personal).
- Registrar (and Admin) have a "Verify QR" screen: scan with the camera where supported, or type
  the reference. It shows valid/invalid, student name, status, completion date, approvers, and
  whether it was already released. Admin sees these details read-only, with no Release button.
  Only the Registrar or an active Registrar release delegate can use "Release" (PIN required).
  The server enforces this at PIN issuance and in the release RPC, including expiry/revocation
  of delegation; an Admin never qualifies as a delegate. Release records the claimant name, whether
  an ID was checked, an optional note, and the time; afterwards the QR shows "Already released".
- If someone else claims, the Registrar sees the student's completed-request comment and
  attachment (authorization letter and valid ID).
- Admin can assign Registrar release coverage in Setup > Delegations. This grants QR
  verification and Release only, not Registrar verification/final-confirmation queues.
  The delegate receives their own PIN and the audit preserves who acted for which Registrar.

## Delegation and administration
- Resigned or removed staff are deactivated, never deleted. The Admin reassigns the position to
  another account.
- Delegation: the Admin sets a temporary delegate for a position with start and end dates. The
  delegate sees that position's queue marked "Acting for X", receives the PIN, and records show
  "Approved by Delegate, acting for Name/Position". Delegation ends automatically. A signatory
  may delegate their own position only if app_settings allow_self_delegation is on (default off
  until the clients confirm).

## Role navigation (structure; see DESIGN.md for the look)
- Phones: bottom NavigationBar (max 4 items, count badges) with go_router StatefulShellRoute.
  Web expanded widths: left navigation rail instead.
  Admin: Staff, Requests, Analytics, Setup. Registrar: Verify, Confirm, Requests, Analytics.
  Signatory: Pending, History.
- The account avatar opens a bottom sheet (dialog on web) with name, role, Profile, and Log out
  (with confirmation).
- Admin > Staff: search and filter chips (All, Signatories, Registrar, Inactive); tapping a row
  opens actions (Deactivate with confirm, Reset password / resend invite, Reassign position).
  "Create staff account" is the floating action button.
- Request lists: search by name, student ID, or reference number; filters for status, term, and
  student type; result count; Export CSV. Tapping a row opens the detail screen. Actions depend
  on status: To verify = Reject + Verify (Registrar); To confirm = Reject + Confirm (Registrar);
  In progress, Rejected, Completed = no bottom bar (the Registrar may have "Reject request" in
  the overflow menu while In progress, only if the clients confirm it); Admin is read-only; a signatory acts only on
  their own turn. There is NO "Review rejection" button.
- Registrar Verify and Confirm tabs are work queues: oldest first, search and filter button, NO
  status chips, rows show waiting time (amber dot at 5+ calendar days). The Requests tab is the
  archive with status chips. Never show a control that cannot change what is on screen.
- Signatory Pending: summary (Pending, Overdue, Done today), oldest first, waiting time per row.
- Setup (Admin): Positions and step order, Delegations, Purposes, Document types, Hold types,
  Terms and privacy text, Allowed email domains and the student email policy, Settings.

## Executive analytics dashboard (Admin, Registrar)
Build ONLY what the clients listed: counts of shiftees and transferees by academic term and
program, primary reasons for shifting/transferring (charts), destination course/department
mapping, term filter, CSV export, "Not enough data yet" empty state. Layout and chart styling per
DESIGN.md. Only Admin and Registrar can read analytics (RLS).
Phase 2 (NOT now): totals by student type/status, office turnaround, trends, overdue alerts, AI
summary. Data requirement now: clearance_approvals stores became_actionable_at and acted_at.

## Email rules
- Staff: the create-staff Edge Function checks allowed_staff_email_domains (Admin-editable;
  default evsu.edu.ph and gmail.com during testing; remove gmail.com before go-live).
  Normalize emails and enforce on the server.
- Students: any valid EVSU or personal email verified by the emailed code (see Student
  identity). The Admin can restrict to EVSU emails only with student_email_policy.
- Status emails to students: one short email per change (submitted, verified, each step approved
  with role name and "step n of m", all approved, rejected, completed). Content: plain language,
  reference number, status in words, next step ("Open the EVSU Clearance website or app and
  check your status with your reference number"). NEVER include a birthdate, staff names,
  comments, hold details, attachment details, or rejection remarks. Footer: "You received this
  because a clearance request was submitted with this email address. If this isn't you, contact
  the Registrar." No button that opens the app.
- Deduplicate so each event sends once. Do not change push behavior.

## Notifications
- Students: email only. Staff: in-app bell and email everywhere, push on mobile. Login alert
  email on every staff sign-in. Daily reminder for pending requests.
- In-app notifications (staff only): bell with unread count left of the avatar, grouped
  Today/Earlier, tap opens the related request and marks it read, Mark all as read, live updates
  with Supabase Realtime, table in_app_notifications with RLS (own rows only), delete rows older
  than 90 days. Registrar: new request to verify, ready for final confirmation, resubmitted,
  student uploaded a proof. Signatory: request reached their step, overdue reminder, student
  uploaded a proof. Never include birthdates, comments, or hold details.

## Profile pictures (staff only)
- Avatar shows the staff photo, else initials; Admin default is the EVSU logo. Profile screen:
  photo, name, email, position, Change photo, Change password. Gallery picker, square crop,
  resize to 512px JPEG under 300KB. Private Storage bucket with signed URLs; users replace only
  their own file; Admin can remove any. Account creation has NO photo field; after the forced
  password change a one-time skippable "Add a profile photo (optional)" prompt appears.
- Staff photos are never shown on student-facing screens.

## Removing data
- Staff accounts are never hard-deleted in the app; the Admin deactivates them.
- Requests are never hard-deleted in the app. Registrar or Admin can Void a request (duplicate,
  wrong student, mistaken submission): reason required, confirm dialog, status Voided, hidden from
  queues and analytics by default, shown under a "Voided" chip, not counted toward the one-active-
  request-per-term rule. Audit-log who, when, why.
- Permanent deletion (privacy requests or retention) is a manual, Admin-only database procedure
  to be defined with the clients and the school's data protection officer.

## Selective enforcement and other rules
- Regular non-graduating FHE-covered students do NOT need term clearance. Clearance is mandatory
  only for Graduating, Graduated, Shiftee, and Transferee students.
- Audit log records every verify/approve/reject/confirm/release/void action.
- Admin can reassign a position to a different staff account.
- Admin/Registrar can export analytics and request lists as CSV (no hold, comment, or attachment
  details).

## App behavior rules
- Confirmation dialogs (showAppConfirmDialog) are required for: Log out, Reject, Verify, Approve,
  final Confirm, Release, Void, deactivate staff, reset password, and discarding unsaved input.
- Every pushed screen has a back arrow. Staff Login always has a back arrow that goes back, or to
  Home if nothing can be popped. After logout, clear all user state/providers and go to Home.
- Async buttons are disabled while busy. Pull-to-refresh on all lists and the status screen.
  Offline banner with Retry. Splash while the session restores. Light haptics on mobile.
- Forms: correct keyboard types, next/done actions, scroll to the first error, "Discard changes?"
  when leaving with unsaved input. Dates are shown as "Oct 28, 2026".
- Privacy in the UI: no birthdates anywhere; no staff photos on student screens; hold and comment
  details only inside the system, never in emails, push, or bell text.

## Rules
- Enable Row Level Security on every table. Never expose private data to anonymous users.
  Public Edge Functions are rate limited and use generic error messages.
- Never put secret keys in the Flutter app or the web build. Use Supabase secrets.
- All colors, text styles, and component styles live in core/theme/app_theme.dart (tokens from
  DESIGN.md). Screens must NEVER hardcode colors, fonts, or radii. Use the shared widgets.
- Work ONE phase at a time. Don't build features I haven't asked for yet.
- After each phase: run `flutter analyze`, fix errors, and give me test steps.
