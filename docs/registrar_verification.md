# Registrar verification

The Registrar home now lists newly submitted requests and requests resubmitted
after a verification rejection. Each request shows the student's name, ID,
birthdate, email, program, academic term, type, submission date, and reference.
The oldest requests appear first, with 25 per page and pull-to-refresh.

Verify removes the request from this queue and makes the first signatory pending.
The order comes from the database's saved steps for that request. Reject opens a
separate reason form with a required reason (up to 2000 characters), a confirmation
dialog, and protection against discarding unsaved input. The student sees that
reason under Registrar verification in Check Status. Both decisions are audited.

This guide covers initial verification. See the
[final confirmation guide](registrar_final_confirmation.md) for completing fully
approved clearances. Notifications, exports, and the student resubmission screen
are outside these screens. The existing database
resubmission function returns verification rejections to this queue.

## Enable in Supabase

After the four existing migrations have been applied:

1. Open `supabase/migrations/202610300005_registrar_verification.sql`.
2. Copy the whole file into your Supabase project's **SQL Editor** and click **Run**.
3. Run this migration once. It adds a guarded Registrar review function and fixes
   the role label for new verification rejection history entries. Existing audit
   entries are preserved.

The review function only allows an active Registrar who has changed their initial
password and is signed in normally. It locks the request and requires it still be
submitted before making either decision. A stale rejection form cannot reject a
request already sent to a signatory. All existing table RLS remains enabled.
The Flutter app uses the public Supabase key and the logged-in Registrar session.

## Run and test on your phone

From the project folder:

```powershell
flutter analyze
flutter test
flutter devices
flutter run -d DEVICE_ID
```

Replace `DEVICE_ID` with your phone or emulator ID from `flutter devices`.
Use the configured `.env`, real program/term entries, and an Admin-created Registrar
account. Complete the Registrar's first-login password change if needed.

1. On Home, submit a clearance request as a student. Save the Student ID,
   birthdate, and reference code. Submit another request for a different student
   so you can try both decisions.
2. Sign in as Registrar. Confirm the requests and their details appear.
3. Tap **Verify** on one request. It leaves the queue. Log out and use **Check
   Status** with that student's ID and birthdate: Registrar verification is
   approved, the first configured signatory is pending, and later steps have
   not been reached. Graduating/undergraduate normally start with Head/SASO;
   alumni normally start with Accountant Designate. Admin configuration can
   change the order for new requests.
4. Sign back in. Tap **Reject** on the other request. Submit a blank reason:
   the app asks for a reason. Enter a reason, submit, and cancel the confirmation:
   nothing is saved. Submit again and confirm **Reject**.
5. Log out and use **Check Status** for the rejected student. Confirm the reason
   appears under Registrar verification. Expand History: it says **Registrar
   rejected** without a staff member's personal name.
6. Start another rejection, type a reason, and press Back. Confirm **Cancel**
   preserves the text and **Discard** returns to the queue.
7. Pull down to refresh, including an empty queue. Disconnect the phone to check
   the offline banner, friendly errors, and retry behavior.

## Automated checks

`flutter test test/registrar_flow_test.dart` covers role routing, verification
loading/double taps, rejection validation and confirmation, the student's displayed
reason/history, discard protection, and failed verification retry.

The existing isolated PostgreSQL test script now also checks all three configured
flows, forbidden roles/recovery sessions, the required reason, rejection history,
resubmission, stale decisions, and simultaneous Verify/Reject. Follow the local
cluster instructions in `docs/database_schema.md`, then run:

```powershell
python supabase/tests/run_schema_checks.py --port 55439
```

Use only the disposable local test cluster for this command, never a hosted or
shared database. It creates and removes its own test database.
