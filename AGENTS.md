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

## Executive analytics dashboard
- Counts of shiftees and transferees by academic term and program
- Charts of primary reasons for shifting/transferring
- Destination course mapping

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
- Professional, academic, official look, aligned with EVSU branding.
- Colors (replace with exact hex values from the EVSU logo):
  primary maroon #800000, accent gold #C9A227, background #FAFAFA,
  text #212121. Status colors: approved green, pending amber, rejected red,
  not-yet-reached gray. Always pair status color with an icon and label.
- Font: Poppins (google_fonts). Material 3, rounded cards (12px radius),
  large tap targets (min 48px height).
- Centralize everything in core/theme/app_theme.dart. Screens must use the theme,
  never hardcoded colors.
- Include the EVSU logo (assets/images/evsu_logo.png) on home and app bar.

## Rules
- Enable Row Level Security on every table. Never expose private data to anonymous users.
- Never put secret keys in the Flutter app. Use .env / Supabase secrets.
- Work ONE phase at a time. Don't build features I haven't asked for yet.
- After each phase: run `flutter analyze`, fix errors, and give me test steps.