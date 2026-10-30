# Staff dashboard

Staff home now shows requests ready for the signed-in signatory's position,
oldest first, with 25 per page. Department-scoped positions only see their own
department's requests. Requests appear after Registrar verification and approval
of every earlier saved step. Pull down to refresh, including when the queue is
empty. Tap a student to open the review screen.

The detail screen shows the student ID, program, term, type, reference, submission
date, and signatory sequence with status labels and icons. Remarks are optional
for Approve and required for Reject. Rejection also needs confirmation. Unsaved
remarks are protected when going back; failed saves preserve the text and recheck
whether the request is still available before allowing another decision.

Approve sends a request to the next configured signatory. After the last
signatory approves, its status is **Awaiting Registrar final confirmation**.
It stays incomplete until the Registrar confirms it in the
[final confirmation screen](registrar_final_confirmation.md). Rejected
requests leave the queue; the student can see the reason in Check Status.
The existing database resubmission function resumes at the rejecting step and
keeps earlier approvals. A student resubmission screen is outside this phase.

## Enable in Supabase

First ensure migrations 001 through 005 have been applied. In Supabase's **SQL
Editor**, paste the whole file
`supabase/migrations/202610300006_staff_dashboard.sql` and click **Run** once.

This migration strengthens the existing database read rules and adds a signatory
review function. All table RLS remains enabled. Decisions use the signed-in staff
session and public client key, never a service-role key in Flutter.
The database locks the request, checks the active account, position, department,
earlier approvals, and displayed step, then saves the decision and audit together.
This prevents double approvals and stale screens from skipping a step.

## Run on your phone

From this project folder:

```powershell
flutter analyze
flutter test
flutter devices
flutter run -d DEVICE_ID
```

Replace `DEVICE_ID` with your Android phone or emulator ID shown by `flutter
devices`. Use your configured `.env` and Admin-created staff accounts. Each staff
member must complete their first-login password change.

1. Submit an alumni clearance as a student, keeping the Student ID and birthdate.
   Sign in as its first configured signatory: it must not appear yet.
2. Log out, sign in as Registrar, and Verify the request. Log out and sign in as
   the first signatory. It should now appear in **Pending requests**.
3. Open the student row. Check the reference, program, term, and signatory order.
   Add optional remarks and tap **Approve**. The request leaves that office's
   queue. The next signatory can now see it; later offices still cannot.
4. Continue through all saved steps. With the default alumni flow, these are
   Accountant Designate, EVSU Alumni Coordinator, and Department Head. Admin
   configuration can change the flow for new requests. A Department Head must
   belong to the student's department.
5. Approve at the last office. Check Status as the student: all signatory steps
   should be approved and the request should say **Awaiting Registrar final
   confirmation**, with no completion date or completed QR.
6. On another request, tap **Reject** with blank remarks: an inline message asks
   for a reason. Enter the reason, tap Reject, then Cancel: nothing is saved.
   Tap Reject again and confirm. Check Status as that student to see the reason
   under the rejecting office and its history entry.
7. Type unsaved remarks and press Android Back. Cancel keeps the text; Discard
   returns to the queue. Pull down to refresh both the queue and details. Turn
   off the connection to check the offline banner and Retry behavior.

## Automated checks

```powershell
flutter test test/staff_flow_test.dart
flutter test test/staff_repository_test.dart
```

These interaction tests cover role routing, optional approval remarks, required
rejection remarks and confirmation, async/double-tap handling, final-review
feedback, failed decisions and lost responses, Android Back, and queue refresh.
The repository tests also exercise the actual Supabase client query and response
parsing against a local HTTP server. They guard against the ambiguous relationship
error caused by the two database links between requests and approval steps.

For database tests, follow the isolated local PostgreSQL instructions in
`docs/database_schema.md` and run:

```powershell
python supabase/tests/run_schema_checks.py --port 55439
```

Use the disposable local test cluster only. The script tests permission boundaries,
department restrictions, earlier-step enforcement, audit remarks, rejection and
resubmission, final-review status, and simultaneous staff approvals. It creates
and removes its own test database; do not aim it at a hosted or shared database.
