# Request recovery and position handover

> Historical phase guide. Resubmission now requires a fresh email-verification
> token. See the [current audit](system_audit_2026_12_26.md) and
> [panel script](panel_test_script.md) for current permissions and controls.

## Apply the database update

After migrations 001–010 have been applied, open
`supabase/migrations/202611020011_request_recovery_and_reassignment.sql`.
Copy the **whole file** into your Supabase project's SQL Editor and click **Run**.
It is safe to rerun. This change has only been tested locally; it does not
automatically update your hosted database. No new Edge Function is needed.

The update preserves requests, approval timestamps, reference codes, and audit
history. Position changes now use an Admin-only database function rather than
direct profile edits. A former holder keeps their account but has no position
until assigned again. Account creation still requires a position.

## What students do

1. Open **Check Status**, enter Student ID and birthdate, and find the rejected request.
2. Read the rejection remarks, then tap **Correct and resubmit**.
3. Re-enter the corrected full name and email. Shiftees and transferees must
   also provide their survey answers again. Shiftees select their destination.
4. Accept the privacy notice and tap **Resubmit request**.
5. Tap **Check Status** on the receipt to return to the refreshed timeline.

The reference code stays the same. A verification rejection returns to
verification, a signatory rejection returns to that signatory, and a final
rejection returns to final confirmation. Earlier approvals stay intact.
Resubmission remains available after the original academic term closes.
Student ID, birthdate, original program, academic term, and student status stay
fixed because changing them would invalidate earlier approvals; contact the
Registrar for corrections to those details.

Only one active request is allowed for a student in each academic term.
Rejected requests count as active, so students must resubmit them rather than
create another. The database also blocks simultaneous duplicate submissions.
Completed requests remain available in history and do not count as active.

Choosing **Regular non-graduating (FHE-covered)** on the request form shows
**Clearance not required** and hides submission. The server also prevents an
exempt request from being created.

## What the Admin does

Open **Admin home → Reassign a position**. Choose the position, the department
when applicable, and an active signatory who has finished password setup.
Review the confirmation and tap **Reassign**.

All previous holders of that position in the selected scope lose its approval
access. The replacement receives its pending requests immediately. Other
departments keep their own heads. If the replacement already holds another
position, they leave that position; the confirmation explains this, and the
Admin should fill the resulting vacancy. Earlier clearance decisions keep
their original actors. No staff accounts are created or deactivated by handover.

## Test on your phone

Run from the project folder with your configured `.env` and Android phone connected:

```powershell
flutter analyze
flutter test
flutter run
```

Use test student details and staff accounts:

1. Reject a request during verification, resubmit, and verify it appears in the
   Registrar queue again.
2. Approve one signatory step, reject the next with remarks, and resubmit.
   Check that the first approval and reference code are unchanged.
3. Finish the signatory steps, reject at final confirmation, and resubmit.
   Check that only final confirmation is pending.
4. Try a second new request with the same Student ID and term while the first
   is pending or rejected. It must be refused. Use Check Status to resume it.
5. Select the FHE-covered regular student option. Check that the exemption
   message appears and no Submit button is available.
6. Reassign a position with pending work. Refresh both staff dashboards: only
   the replacement should see that position's actionable requests. For a
   department head, verify another department's assignment is unchanged.
7. In Supabase Table Editor, inspect `audit_log`: each successful verify,
   approve, reject, or final confirmation has one row with actor, action,
   timestamp, and supplied remarks. Failed actions add no row.

For database regression tests, use the isolated local PostgreSQL cluster
described in `supabase/tests/run_schema_checks.py`, then run:

```powershell
python supabase/tests/run_schema_checks.py --port 55439
```

This suite creates and drops its own temporary database. It checks audit
rollback, access controls, rejection stages, concurrent submissions, and
position handover. Never point it at a hosted database.
