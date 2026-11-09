# Staff lists, signatory queue, and History

Admin Staff now uses compact initials rows with name, email, position and status.
Search checks every authorized page, including names, emails, positions and
departments. Filters are All, Signatories, Registrar and Inactive. The latter
includes inactive accounts; the role filters include both active and inactive
accounts of that role.

Tap a row for its details and Deactivate/Reactivate, Reset password / resend
invite, and Reassign position actions. Deactivation is red and requires
confirmation. Reset also requires confirmation and is disabled for inactive
accounts. Reassign opens the existing Positions form; choose the office and its
replacement there. Registrar accounts have no signatory position to reassign.
The existing create floating button appears only on Staff and shrinks on scroll.

Pending now has totals, search and student-type/Overdue filters. Requests remain
ordered by submission time, oldest first, as before. Search and totals cover all
authorized pages; filters do not change the summary totals. Rows show the
program, student type, elapsed time at the current step, and an Overdue badge.
There are no birthdates or contact details in these lists.

The selected overdue limit is **five calendar days (120 hours, weekends
included)**, measured from the current approval's saved `became_actionable_at`.
It is only a visual indicator: it does not reject, escalate or notify anyone.
Missing timestamps show "Waiting time unavailable" and are not marked overdue.
No submission-time estimate is substituted for an unknown step timestamp.
The existing pending read additionally selects this saved timestamp; its role,
status filters and decision calls are unchanged. Migration 009 supplies and
backfills the column and must already be applied.

The request detail has a fixed Reject/Approve bar, including above the keyboard.
Both actions require confirmation, disable duplicate taps while busy, retain
remarks on cancellation/failure, and use the same existing decision RPC.

## Apply the History read

Apply migrations 001-012 first, then open
[`202611090013_signatory_history.sql`](../supabase/migrations/202611090013_signatory_history.sql),
copy its complete contents into the Supabase SQL Editor, and click **Run**.
The migration is safe to rerun. No Edge Function deployment is needed.

This is the protected backend read authorized for History and daily totals.
It reads existing audit events and makes no changes to requests, decisions,
staff accounts, or their existing table permissions. It returns only the
signed-in active signatory's own approvals and rejections. Anonymous users,
other roles, inactive/first-login accounts and recovery sessions cannot call it.
The caller cannot choose another staff member's identity. Contact details,
birthdates, push tokens and staff identities are omitted.

History shows decisions newest first, with server search, approval/rejection
filters, pagination, and pull-to-refresh. Tap an entry to see its reference,
position, term and saved remarks. It retains earlier decisions after the request
is completed, resubmitted, or assigned to another signatory. New decisions appear
after approval/rejection or pull-to-refresh. Direct access to past requests stays
restricted; History has no decision buttons.

**Done today** counts this account's saved approve/reject actions during the
current Philippine calendar day, starting at midnight in `Asia/Manila`. Multiple
reviews of a resubmitted request count as separate decisions. Searching History
does not filter this daily total. Dates shown in History use Philippine dates.
Refresh after midnight to update the daily total. If migration 013 is missing,
History explains the setup step; Pending remains usable and offers a daily-total
retry instead of showing a false zero.

## Run and test

In PowerShell in the project folder, with a phone connected or emulator running:

```powershell
flutter analyze
flutter test
dart run tool/prepare_public_config.dart
flutter run --dart-define-from-file=.dart_tool/public_config.json
```

1. Admin Staff: search by name, email or position and try all four chips. Include
   accounts beyond the first 25. Check that nonmatching filters have a useful
   empty state and can be cleared.
2. Tap a staff row. Cancel deactivation, then confirm it on a test account. Check
   the inactive status, disabled reset action, and confirmed reactivation. Try a
   confirmed reset and check the email. Reassign should open Positions without
   immediately changing anything.
3. Scroll Staff down/up: the create button shrinks/expands. Switch to another tab:
   no create button should appear. Open Create and use Back to return.
4. Signatory Pending: compare totals with the list. Search and filter by student
   type. A request actionable for at least five full days should be overdue; an
   older submission that only just reached this step should not be overdue.
5. Open a request and scroll. Reject/Approve must remain visible. Open the keyboard
   to enter remarks. Cancel each confirmation and check no decision was saved.
   Reject requires a reason; Approve may have blank remarks. Confirm an action
   and check that the queue shrinks, History gains an entry, and Done today rises.
6. History: search a reference and try Approved/Rejected filters. Open an entry
   and check its date/remarks. Pull to refresh, including when the list is empty.
   Sign out and use another signatory account: the first account's decisions must
   not appear. Check on a small phone and with larger system text.

Database checks run only against an isolated local PostgreSQL cluster:

```powershell
python supabase/tests/run_schema_checks.py --port 55439
```

They include existing lifecycle/RLS tests plus own-history authorization,
anonymous/wrong-role/recovery rejection, safe response fields, paging, search,
daily totals and unchanged direct access to completed requests.
