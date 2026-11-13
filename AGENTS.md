# EVSU Ormoc Student Clearance Management System

## Project
Mobile-only app (Android first, iOS-compatible) built with Flutter + Supabase.
The user is a non-programmer. Explain what you did in simple terms after each task,
keep code simple and well-commented, and tell me exactly what to run to test it.
**Before building or changing ANY screen or widget, read DESIGN.md and follow it.**
This file covers what the app does; DESIGN.md covers how it looks.

## Stack
- Flutter (Dart), Riverpod for state, go_router for navigation, fl_chart, google_fonts
- Supabase: Postgres, Auth (staff only), Row Level Security, Edge Functions, pg_cron
- Firebase Cloud Messaging for push notifications + email. NO SMS.

## Roles
1. Student: NO account. Requests clearance and checks status using Student ID
   + birthdate. Provides email; device push token is saved with the request.
2. Staff/Signatory: NO self sign-up. The Admin creates their account (name, email,
   position, department). They receive an invite/temp password and must set a new
   password on first login. Standard Supabase email + password auth.
3. Registrar: (a) verifies each student request is genuine BEFORE it goes to
   signatories, (b) gives final confirmation. Does not manage staff accounts.
4. Admin: creates/deactivates staff accounts, manages positions and step order.
   Created manually in Supabase. Account creation must run in a Supabase Edge
   Function using the service role key, NEVER in the Flutter app.

## Request lifecycle
Submitted -> Registrar Verified -> signatories in order -> Registrar Final
Confirmation -> Completed. Any signatory or the Registrar can Reject with remarks.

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

## Student features
- Request clearance without an account; shows a reference code after submitting
- Check status/history with Student ID + birthdate (timeline view)
- Mandatory exit survey for Shiftees and Transferees: dropdown of reasons
  (Financial Difficulties, Academic/Course Difficulty, Personal/Relocation Reasons,
  Other). Choosing "Other" must reveal a text field to type their own reason.
- Shiftees also pick the destination course/department.
- Students can revisit anytime to see status/history, including "Completed".
- Completed screen shows reference code, completion date, and a QR code.

## Student email updates
- Students are notified by email only for now (no link that opens the app).
- Send one short email for every status change: submitted (confirmation), Registrar
  verified, each signatory step approved (role name + "step n of m"), all signatories
  approved (waiting for final confirmation), rejected, completed. Deduplicate so each event
  sends once. Use the notification queue. Do not change push behavior.
- Email content: plain language, reference code, status in words, and the next step, e.g.
  "Open the EVSU Clearance app and tap Check status. You'll need your Student ID and
  birthdate." NEVER include the birthdate, Student ID, the student's email, staff names, or
  rejection remarks (for rejections say "open the app to see the reason and resubmit").
  Footer: "You received this because a clearance request was submitted with this email
  address. If this isn't you, contact the Registrar."
- No buttons or links that open the app.

## Staff features
- Login (email + password), forced password change on first login, forgot password
- Dashboard of pending requests for their position, only when it's their turn
- Approve/reject with remarks
- Login alert (push + email) whenever a signatory account logs in
- Daily reminder notification for pending requests

## Role navigation (structure; see DESIGN.md for the look)
- Registrar Verify and Confirm tabs are work queues: sorted oldest first, with search and
  the filter button (term, student type) but NO status chips, since every row has the same
  status. Rows show the waiting time ("2 days") on the right instead of a status badge,
  with an amber dot when overdue (5 or more calendar days). The Requests tab keeps the
  status chips because its statuses differ.
- Never show a filter, chip, or control that cannot change what is on screen.
- Role shells use a bottom NavigationBar (max 4 items, count badges for pending work)
  with go_router StatefulShellRoute so tabs keep their state.
  Admin: Staff, Requests, Analytics, Positions.
  Registrar: Verify, Confirm, Requests, Analytics.
  Signatory: Pending, History.
- The account avatar (top right) opens a bottom sheet with name, role, Profile, and Log out
  (with the confirmation dialog).
- Admin > Staff: search and filter chips (All, Signatories, Registrar, Inactive); tapping a
  row opens a bottom sheet with Deactivate (confirm), Reset password / resend invite, and
  Reassign position. "Create staff account" is the floating action button.
- Request lists (Registrar Verify/Confirm/Requests, Admin Requests): search by name,
  student ID, or reference code; filters for status, term, and student type; result count;
  Export CSV. 
- Tapping a row opens the detail screen. Actions depend on the request status:
  To verify: Reject + Verify (Registrar). In progress: no bottom bar; the Registrar
  may have "Reject request" in the overflow menu (remarks required, confirm dialog)
  only if the clients confirm it. To confirm: Reject + Confirm (Registrar). Rejected:
  no actions; show a read-only box with the rejecting office, remarks, and date.
  Completed: no actions. Admin: read-only, no actions. Signatory: Approve/Reject only
  when it is their turn. There is NO "Review rejection" button.
- The database must enforce valid status transitions (for example, no Verify on a
  Completed request) in the RPC functions and RLS, not only in the UI.
- Signatory Pending: summary (Pending, Overdue, Done today), oldest first, waiting time
  per row, overdue indicator, Reject/Approve on the detail screen, plus a History tab.

## Executive analytics dashboard (Admin, Registrar)
Build ONLY what the clients listed:
- Counts of shiftees and transferees by academic term and program
- Primary reasons for shifting/transferring (charts)
- Destination course/department mapping
- Filter by academic term. Layout and chart styling per DESIGN.md, fl_chart, CSV export.
- Show "Not enough data yet" when there are too few requests.
Only Admin and Registrar can read analytics (RLS).

Phase 2 (NOT now, only if the clients ask): totals by student type/status,
office turnaround and bottleneck reports, trends, overdue alerts, AI summary.

Data requirement now (for later use): clearance_approvals stores
became_actionable_at and acted_at for every step.

## Selective enforcement
Regular non-graduating FHE-covered students do NOT need term clearance. Mandatory
only for Graduating, Graduated, Shiftee, Transferee students.
They see "Clearance not required".

## Additional requirements
- Audit log: record every verify/approve/reject/confirm action (who, what, when, remarks).
- Rejected requests: student sees the reason and can resubmit; the request resumes
  at the step that rejected it.
- Only one active request per student per academic term.
- Admin can reassign a position to a different staff account.
- Request form shows a data privacy notice with a required consent checkbox.
- Admin/Registrar can export analytics and request lists as CSV.

## App behavior rules
Confirmation dialogs (showAppConfirmDialog) are required for: Log out, Reject, final
Confirm/Complete, deactivate staff, reset password, and discarding unsaved form input.

Navigation:
- Every pushed screen has a back arrow. Staff Login always has a back arrow that goes back,
  or to Home if there is nothing to pop. Android system back behaves the same.
- After logout: clear all user state/providers, go to Home. Staff Login must remain
  reachable with a working back arrow.

Loading and feedback behavior:
- Async buttons are disabled while busy and prevent double taps.
- Pull-to-refresh on the status screen and on every staff, registrar, and admin list.
- Show an offline banner with Retry when there is no connection; network errors offer Retry.
- Show a splash while the session is restored on app start; sign-out shows a blocking loader.
- Light haptic feedback on primary actions and confirmations.
- Forms: correct keyboard types, next/done actions, tap outside to dismiss, scroll to the
  first field with an error, and ask "Discard changes?" when leaving with unsaved input.
- Dates are shown as "Oct 28, 2026" (never dd/mm/yyyy).

Privacy in the UI:
- Never show birthdates in lists. Never show staff personal names or photos on student-facing
  screens; show roles (for example "Registrar verified").

## In-app notifications (staff only)
- Bell icon in the app bar left of the avatar with an unread count badge. Opens a
  notifications screen: grouped Today/Earlier, icon by type, title, one-line text,
  time ago, unread dot, tap to open the related request/tab and mark read, "Mark all
  as read", pull-to-refresh. Badge updates live with Supabase Realtime.
- Table in_app_notifications (recipient profile, type, title, body, request_id,
  created_at, read_at) with RLS: each user reads/updates only their own rows.
  Created by the same database events that queue push/email. Never include birthdates.
  Delete rows older than 90 days.
- Registrar: new request to verify, ready for final confirmation, resubmitted.
  Signatory: request reached their step, overdue reminder. Students get no bell.
- Tapping a push notification opens the same destination.

## Profile pictures (staff only)
- Account creation has NO photo field. After the forced password change on first login,
  show a one-time skippable prompt "Add a profile photo (optional)" with Choose photo and
  Skip; do not show it again once skipped or set. Staff can change or remove their photo
  anytime from Profile. The Admin can remove any photo but cannot set one for someone else.
- Avatar shows the staff photo, else initials; Admin default is the EVSU logo.
- Profile screen (from the avatar sheet): photo, name, email, position, Change photo,
  Change password. Pick from gallery, square crop, resize to 512px JPEG under 300KB.
- Supabase Storage private bucket with signed URLs; users can upload/replace only their
  own file; Admin can remove any. Never show staff photos to students.

## Rules
- Enable Row Level Security on every table. Never expose private data to anonymous users.
- Never put secret keys in the Flutter app. Use .env / Supabase secrets.
- All colors, text styles, and component styles live in core/theme/app_theme.dart (tokens
  from DESIGN.md). Screens must NEVER hardcode colors, fonts, or radii. Use the shared
  widgets listed in DESIGN.md.
- Work ONE phase at a time. Don't build features I haven't asked for yet.
- After each phase: run `flutter analyze`, fix errors, and give me test steps.