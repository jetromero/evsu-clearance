# Delegation and administration

Run the entire `supabase/migrations/202612250027_delegation_administration.sql`
once in Supabase SQL Editor, after migration 026. The transaction commits on
success. No Edge Function deployment or new secret is required for this phase.

The migration reuses the delegation support from approval security. It renames
the physical table to `delegations`, preserving IDs and dates, and leaves a
protected compatibility view for the existing approval/PIN functions.
Historical creators are left NULL because they were not recorded; new delegations
always record the signed-in creator. Direct client writes are denied, including
Admin writes: use the secure RPCs.

Default settings are inserted only when missing:

| Key | Default |
| --- | --- |
| approval_pin_required | true |
| approval_pin_grace_minutes | 0 |
| show_approver_names_to_students | true |
| allow_self_delegation | false |
| web_inactivity_minutes | 30 |

`web_inactivity_minutes` is the existing inactivity setting read by Flutter; no
second competing inactivity key is added. Existing configured values are retained.

## RPCs

Call these through Supabase using the acting user's signed-in session. SQL Editor
does not represent a signed-in staff member and cannot exercise these role checks
without a test Auth context.

```dart
await supabase.rpc('create_delegation', params: {
  'p_position_id': positionId,
  'p_delegator_profile_id': positionOwnerId,
  'p_delegate_profile_id': delegateId,
  'p_starts_at': startsAt.toUtc().toIso8601String(),
  'p_ends_at': endsAt.toUtc().toIso8601String(),
}); // returns the delegation UUID

await supabase.rpc('revoke_delegation', params: {
  'p_delegation_id': delegationId,
});

final actingFor = await supabase.rpc('get_delegated_queue'); // signatory
final waiting = await supabase.rpc('get_inactive_staff_waiting_requests'); // Admin

await supabase.rpc('reassign_position', params: {
  'p_position_id': positionId,
  'p_staff_id': replacementId,
  'p_department_id': departmentId, // null for campus-wide positions
});
```

Both parties must be active signatories with password setup completed. The
delegator must actually own the position; the delegate must have an assigned
signatory position so the existing staff app can open its queue. Delegation does
not grant Registrar/Admin powers. Department scope comes from the owner, never
from caller-supplied data. Overlapping windows for the same position/department,
self-delegation to oneself, invalid dates and expired end dates are rejected.

Admin may create/revoke delegations. With `allow_self_delegation=true`, a signatory
may create/revoke only for their own assigned position. A delegate cannot delegate
the borrowed position onward or revoke the owner's delegation.

The existing Pending screen and count queries pick up active delegated requests
through RLS after refresh. `get_delegated_queue` supplies request IDs and
`acting_for_name`, `acting_for_position`, and `ends_at` for a future queue badge.
`get_inactive_staff_waiting_requests` supplies pending request, inactive account,
position and department details for Admin Setup integration. This SQL phase does
not add Setup controls, an inactive-staff report screen, or the queue badge widget.

Authority starts at `starts_at` and ends exactly at `ends_at` according to server
time. No cron job is needed. Refresh removes expired work from the queue, and
every action rejects stale authority even if an older screen or PIN is still
open. Existing PIN email goes to the **acting delegate**. The approval and audit
records keep both the delegate snapshot and the represented owner's snapshot.
Verify, Final Confirm and Release remain restricted to their existing roles.

Reassigning a position changes the directory and who can work its pending queue;
request IDs, approvals and attachments are untouched. Deactivation keeps saved
approval names. Delegations are revoked when the owner changes position or
department, or either participant is deactivated. Reactivation does not revive
them. Historic approvals before snapshot tracking are not backfilled with guessed
names.

## What to test

1. As Admin, schedule a future delegation. It must give no queue access or PIN
   authority before the start. During the window, the delegate sees the owner's
   current pending requests and can read their comments/attachments.
2. Check a department-scoped delegation against two departments: only the owner's
   department should be accessible. Earlier/unreached steps must remain unavailable.
3. Issue an Approve PIN to the delegate. Verify its recipient and approve. Check
   `approver_name`, `approver_position`, `acted_for_name` and audit snapshots.
4. Issue a PIN, then revoke the delegation or let it expire. The pending queue
   disappears on refresh, and the already-issued PIN must not authorize an action.
5. With self-delegation off, signatory create/revoke must fail. Turn it on and test
   the owner's own position, another position, self-to-self, overlapping dates,
   inactive accounts and delegates trying to delegate onward.
6. Deactivate an approver and confirm old approval/audit names remain unchanged.
   Deactivate the next position owner; the Admin waiting RPC must list the request.
   Reassign using the existing Setup action; the replacement must see it and the
   inactive-account report must clear it. Old request links and history must survive.
7. Test direct table writes and anonymous/Registrar delegation calls: denied.
   Confirm existing PIN settings, student name visibility and inactivity timeout
   values were preserved when applying the migration.

Local checks, with the isolated PostgreSQL server running on port 55439:

```powershell
$env:PATH = 'C:/Program Files/PostgreSQL/18/bin;' + $env:PATH
python -u supabase/tests/run_schema_checks.py --port 55439
flutter analyze
```

Local database checks emulate Auth and Storage. Verify actual PIN email delivery
and refresh behavior in your Supabase test project before production use.
