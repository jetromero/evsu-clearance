# EVSU Ormoc Student Clearance Management System

## Project
Mobile-only app (Android first, iOS-compatible) built with Flutter + Supabase.
The user is a non-programmer. Explain what you did in simple terms after each task,
keep code simple and well-commented, and tell me exactly what to run to test it.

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

## Staff features
- Login (email + password), forced password change on first login, forgot password
- Dashboard of pending requests for their position, only when it's their turn
- Approve/reject with remarks
- Login alert (push + email) whenever a signatory account logs in
- Daily reminder notification for pending requests

## Executive analytics dashboard (Admin, Registrar)
Build ONLY what the clients listed:
- Counts of shiftees and transferees by academic term and program
- Primary reasons for shifting/transferring (charts)
- Destination course/department mapping
- Filter by academic term. Compact Claude-style layout, fl_chart, CSV export.
- Show "Not enough data yet" when there are too few requests.
Only Admin and Registrar can read analytics (RLS).

Phase 2 (NOT now, only if the clients ask): totals by student type/status,
office turnaround and bottleneck reports, trends, overdue alerts, AI summary.

Data requirement now (for later use): clearance_approvals stores
became_actionable_at and acted_at for every step.

## Selective enforcement
Regular non-graduating FHE-covered students do NOT need term clearance. Mandatory
only for Graduating, Graduated, Shiftee, Transferee students.

## Additional requirements
- Audit log: record every verify/approve/reject/confirm action (who, what, when, remarks).
- Rejected requests: student sees the reason and can resubmit; the request resumes
  at the step that rejected it.
- Only one active request per student per academic term.
- Admin can reassign a position to a different staff account.
- Regular non-graduating FHE-covered students see "Clearance not required".
- Request form shows a data privacy notice with a required consent checkbox.
- Admin/Registrar can export analytics and request lists as CSV.
- Completed screen shows reference code, completion date, and a QR code.

## Design
Goal: a calm, polished, modern look with an editorial feel, inspired by the
Claude app and shadcn/ui principles. Do NOT use any third-party UI kit; use
Flutter Material 3 widgets, fully restyled through one central theme.

Colors (replace maroon with the exact EVSU hex when known):
- Background: warm off-white #FAF9F5
- Surface/cards: #FFFFFF
- Border: #E8E6DC (1px)
- Text: #1F1E1D, muted text: #6B6A65
- Primary (accent): maroon #800000, used for main buttons and key highlights only
- Secondary accent: gold #C9A227, used very sparingly
- Status: approved green, pending amber, rejected red, not-yet-reached gray;
  always paired with an icon and a text label

Typography (google_fonts):
- Headings: Lora (or Source Serif 4), semi-bold
- Body and UI text: Inter
- Clear hierarchy: large headings, comfortable 1.5 line height, no all-caps text

Density and shape (compact, like the Claude mobile app):
- Body text 15px; field labels 13px medium, muted; helper/error text 12px;
  screen titles 24px serif; card titles 20px serif; app bar title 16px,
  toolbar height 52.
- Text inputs: 44px visual height, 12px radius, 14px horizontal padding, 15px
  text, white fill, 1px border #E8E6DC, maroon 1.5px border on focus, muted
  placeholder text. NO character counters (counterText: '') unless within 10
  characters of the limit.
- Buttons: 44px visual height, fully rounded (pill, radius 999), 15px semibold,
  18px icons. Primary = filled maroon; secondary = soft tonal fill #F0EEE6 with
  no border; text button for low emphasis. Keep the 48px tap target using
  MaterialTapTargetSize.padded.
- Dropdowns/selects: NEVER use the default Material dropdown popup. Use a
  tappable field that opens a modal bottom sheet (20px top radius, drag handle,
  title, rows 48px tall with a check icon on the selected item, "Other" option
  supported). Date fields look like inputs and open the native date picker.
- Cards: 16px radius, 16px padding, 1px border or tonal fill, no shadow. Never
  nest a card inside a card. Form screens put fields directly on the page
  background, not inside a card.
- List rows: tonal rounded rows (16px radius), 52px tall, trailing chevron or
  status badge, 8px between rows.
- Spacing: screen padding 16; label to field 6; between fields 12; between
  sections 24. Icons 20px.
- Bottom sheets and dialogs: 20px radius, calm, minimal. Snackbars floating
  with 12px radius.

Rules:
- All colors, text styles, and component styles live in core/theme/app_theme.dart.
  Screens must NEVER hardcode colors, fonts, or radii.
- Build reusable widgets (AppCard, StatusBadge, PrimaryButton, SecondaryButton,
  AppTextField, EmptyState, SectionHeader) and use them on every screen.

## UX patterns (Claude-mobile style)
Dialogs and confirmations:
- Reusable showAppConfirmDialog(title, message, confirmLabel, destructive). Centered
  card, 20px radius, 20px padding, title 18px semibold, message 14px muted, two
  equal-width pill buttons side by side: Cancel (outlined) on the left, confirm on
  the right (destructive = red #C73E3A filled, otherwise maroon). Tap outside = cancel.
- Require confirmation for: Log out, Reject, final Confirm/Complete, deactivate staff,
  reset password, discard unsaved form input.

Loading states:
- Buttons that trigger async work show a 18px spinner and a progress label
  ("Signing in...", "Submitting..."), are disabled while busy, and prevent double taps.
- Lists and the status screen use skeleton placeholders, not bare spinners.
- Sign-out shows a small blocking loader card ("Signing out...") until done.
- App start shows a splash (logo + small spinner) while the session is restored.
- Pull-to-refresh on the status screen and all staff/registrar/admin lists.

Navigation:
- Every pushed screen has a back arrow. Staff Login always shows a back arrow
  that goes back, or to Home if there is nothing to pop. Android system back behaves
  the same.
- After logout: clear all user state/providers, go to Home, and Staff Login must
  still be reachable with a working back arrow.
- Forms with unsaved input ask "Discard changes?" (confirm dialog) on back.

Feedback and errors:
- Friendly inline error box for failed login ("Incorrect email or password"),
  network errors with a Retry action, and floating snackbars for success.
- Offline banner at the top when there is no connection.
- Light haptic feedback on primary actions and confirmations.
- Keyboard: correct input types, next/done actions, tap outside to dismiss, scroll
  to the first field with an error.
- Dates are shown as "Oct 28, 2026" (never dd/mm/yyyy).

Status timeline (student Check Status screen):
- No card inside a card. One card per request.
- Header: status as 20px serif title, program (14px muted), term (13px muted).
- Reference code: short, monospace 16px with a copy icon button; show "Copied".
- Timeline rows: 20px status icon on a thin vertical line (check = done, clock =
  pending, x = rejected, empty circle = not yet reached). Next to it the step name
  (15px medium; muted if not yet reached) and ONE small 13px text line below it,
  colored by status: "Approved · Oct 28, 2026", "Pending", "Not yet reached".
  NO pill/chip on timeline rows.
- First step is "Request submitted" with just the date (never "Approved").
- Rejected steps show the remarks in a soft tonal box under the row.
- "History" section: a plain header row (15px medium + chevron that rotates),
  collapsed by default; entries are simple rows with 12px vertical padding, a thin
  divider, event name + date. No tonal block around the header. Show roles
  (e.g. "Registrar verified"), never staff personal names.

## Navigation and layout (Admin, Registrar, Signatory)
- Role shells use a bottom NavigationBar (max 4 items, icon + label, count badges
  for pending work) with go_router StatefulShellRoute so tabs keep their state.
  Admin: Staff, Requests, Analytics, Positions. Registrar: Verify, Confirm,
  Requests, Analytics. Signatory: Pending, History.
- App bar: screen title + account avatar only. The avatar opens a bottom sheet with
  name, role, and Log out (with the confirmation dialog). No logo in app bars, no
  refresh icon: use pull-to-refresh.
- Logo appears only on Home and the Login body. Inner screens have a back arrow +
  title only.
- Extended floating action button only for the main create action ("Create staff
  account" on Admin > Staff). It collapses to an icon on scroll.
- List rows are compact (about 64px): avatar/initials, title, one muted line, status
  dot/badge at the right. Row actions live in a bottom sheet opened by tapping the
  row, never as big buttons inside each row. Lists have a search field and filter
  chips.
- Signatory Pending: summary strip (Pending, Overdue, Done today), oldest first,
  waiting time per row, overdue indicator, no birthdates in lists. Detail screen has
  a fixed bottom bar with Reject (outlined) and Approve (filled), both with
  confirmation.

## Compact lists and request rows
- Request lists (Registrar Verify/Confirm/Requests, Admin Requests) are FLAT divided
  lists on the page background: no card, no fill, 1px divider, light tint only on press.
- Row = 2 lines, about 60px, 16px side padding, 12px vertical padding, one shared left
  edge. Line 1: student name (15px medium) left, status right. Line 2 (12.5px muted,
  ellipsis at the end only): reference code (monospace) · program CODE (e.g. BSEE,
  never the full program name) · student type. Full details live on the detail screen.
- Status = small colored dot + 12px text, right-aligned, no pill, no icon. Maroon dot:
  needs Registrar action (To verify, To confirm); amber: In progress; green: Completed;
  red: Rejected.
- Header: one row with a 40px search field (search icon inside, hint "Search name,
  ID or code", no label above, 1px maroon focus border) + a filter icon button that
  opens a bottom sheet (term selector, student type) and shows a dot when filters are
  active. Then a row of status chips with 16px side padding and a fade at the clipped
  edge. Then one muted line with the result count + current term, and Export CSV as an
  icon button on its right.
- Term and other selectors use AppSelectField (bottom sheet), never the Material
  dropdown.
- Tapping a row opens the detail screen with the actions in a fixed bottom bar.

## In-app notifications (staff only)
- Bell icon in the app bar left of the avatar with an unread count badge. Opens a
  notifications screen: grouped Today/Earlier, icon by type, title, one-line text,
  time ago, unread dot, tap to open the related request/tab and mark read, "Mark all
  as read", pull-to-refresh. Badge updates live with Supabase Realtime.
- New table in_app_notifications (recipient profile, type, title, body, request_id,
  created_at, read_at) with RLS: each user reads/updates only their own rows.
  Created by the same database events that queue push/email. Never include birthdates.
  Delete rows older than 90 days.
- Registrar: new request to verify, ready for final confirmation, resubmitted.
  Signatory: request reached their step, overdue reminder. Students get no bell.
- Tapping a push notification opens the same destination.

## Profile pictures (staff only)
- Avatar shows the staff photo, else initials; Admin default is the EVSU logo.
- Profile screen (from the avatar sheet): photo, name, email, position, Change photo,
  Change password. Pick from gallery, square crop, resize to 512px JPEG under 300KB.
- Supabase Storage private bucket with signed URLs; users can upload/replace only their
  own file; Admin can remove any. Never show staff photos to students.

## Rules
- Enable Row Level Security on every table. Never expose private data to anonymous users.
- Never put secret keys in the Flutter app. Use .env / Supabase secrets.
- Work ONE phase at a time. Don't build features I haven't asked for yet.
- After each phase: run `flutter analyze`, fix errors, and give me test steps.