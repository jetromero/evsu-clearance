# Registrar final confirmation

Registrar home now has a **Final confirmation** button. It opens a separate queue
of requests approved by every saved signatory, oldest ready request first, with
25 per page. Each card shows the student, reference, program, term, student type,
and number of approvals. Pull down to refresh, including an empty queue.

Tap **Confirm**, then confirm the dialog to mark clearance **Completed**. The
database records the completion date, Registrar identity, and audit entry in the
same transaction. Completed requests leave this queue. Students can still use
their Student ID and birthdate in **Check Status** to see Completed, the saved
date, reference code, and QR code. The date comes from the database, not the phone.

Confirm is disabled while saving and shows **Confirming...**. Canceling the
dialog changes nothing. After an uncertain network response, the list reloads
before another action is allowed, since completion may already have been saved.
The database also prevents a second confirmation from changing the original date.

## Enable in Supabase

After migrations 001 through 006 have been applied:

1. Open `supabase/migrations/202610300007_registrar_final_confirmation.sql`.
2. Copy the whole file into your Supabase project's **SQL Editor** and click **Run**.
3. Run this migration once, then restart the Flutter app.

Only an active Registrar signed in normally, with the initial password change
completed, can load the queue or confirm a request. Both functions verify that
Registrar verification exists, the signatory snapshot is nonempty, all approvals
are approved, and the request is awaiting final confirmation. Pending, rejected,
and already completed requests cannot be completed through this screen.
All existing table RLS stays enabled; no secret keys are needed in Flutter.

## Run and test on your phone

From the project folder:

```powershell
flutter analyze
flutter test
flutter devices
flutter run -d DEVICE_ID
```

Replace `DEVICE_ID` with your phone or emulator ID from `flutter devices`.

1. Submit a student request, verify it as Registrar, and approve each step through
   the staff accounts in its configured order. Keep the Student ID and birthdate.
   An alumni request normally has three signatories, which makes it convenient
   to test. The flow remains configurable in the database.
2. Before the last signatory approves, sign in as Registrar and open **Final
   confirmation**: the unfinished request must not appear.
3. Approve at the last signatory, then sign in as Registrar and open **Final
   confirmation** again. The request should show **All signatories approved**.
4. Tap **Confirm**, then **Cancel**. The request stays in the queue.
5. Tap **Confirm** again and confirm the dialog. Check for the completion message
   and date; the request should leave the queue. Refresh to confirm it stays gone.
6. Log out and open **Check Status** using that student's ID and birthdate. It
   should show **Completed**, the completion date in the format `Oct 30, 2026`,
   the same reference, and a QR code. Refresh or revisit: the date stays the same.
7. Open Final confirmation again and use its back arrow or Android Back: both
   return to Registrar home. Pull down on an empty queue to refresh it.

## Automated checks

```powershell
flutter test test/registrar_final_test.dart test/registrar_final_repository_test.dart
```

These tests cover navigation/role guards, cancel/confirm, async loading and double
taps, saved dates on student status, retry and lost responses, empty-list refresh,
and actual Supabase client RPC calls and response parsing against a local HTTP
server. Missing migration 007 produces a useful setup message in the app.

Database regression checks use the isolated local PostgreSQL setup from
`docs/database_schema.md`:

```powershell
python supabase/tests/run_schema_checks.py --port 55439
```

Use only the disposable local test cluster, never a hosted/shared database. The
tests cover permissions, earlier-step completeness, saved timestamps and audit,
completed-request exclusion, and concurrent confirmations. The test script creates
and removes its own database.
