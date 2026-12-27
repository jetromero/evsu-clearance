# Approval PINs and web inactivity

Apply `supabase/migrations/202612240024_approval_security.sql` once after 023.
Then deploy from the project directory:

```powershell
npx.cmd supabase functions deploy request-approval-pin
```

The function reuses the existing email provider secrets and `ALLOWED_WEB_ORIGINS`.
No new secret goes into Flutter. It validates the staff JWT with Auth, rejects
inactive/password-setup/recovery sessions, and sends only to the server-resolved
staff email. `approval_pins` has RLS and no direct client or service-role grants;
privileged functions alone access it. PINs are stored as salted bcrypt hashes.

Request a PIN using POST `/functions/v1/request-approval-pin`, with the staff
access token in Authorization and JSON:

```json
{"request_id":"REQUEST_UUID","action":"approve"}
```

Actions are `verify`, `approve`, `confirm`, `release`. The six-digit PIN is emailed,
never returned by the endpoint. One send per staff member per 60 seconds; requesting
a replacement invalidates earlier unused PINs for that request/action. A failed
email send still uses the cooldown. PINs expire after 10 minutes and permit five
attempts. They bind to the staff member, request, action and Auth session.

Pass `p_pin` to the existing `review_submitted_clearance_request`,
`review_signatory_clearance_request`, or `confirm_clearance_completion` RPC.
The new `release_clearance_request` takes `p_request_id`, `p_claimant_name`,
`p_id_checked`, optional `p_note`, and `p_pin`. Release is recorded once in
`request_releases`; the existing request remains completed and the release record
identifies it as claimed. Reject uses the existing remarks/confirmation flow and
does not require a PIN.

Migration 026 renames the physical table to `releases` and retains
`request_releases` as a protected compatibility view. See
[completion and claiming](completion_and_claiming_setup.md) for QR verification,
completed comments and authorization attachments.

**Treat `{error: "..."}` as failure.** Wrong PINs return this shape rather than a
SQL exception so the failed-attempt count commits. No action, approval or audit
success is recorded on failure. Exceptions still indicate unauthorized/stale
actions. Successful final confirmation retains the existing completion timestamp.

The approval screens now collect PINs through `ApprovalPinSheet`; apply migration
025 for student approver-name visibility as well. See
[UI tests](approval_pin_ui_tests.md) for Verify, Approve, Final Confirm, Release
and the web inactivity warning.

Admin-editable `app_settings` keys:

| Key | Default | Behavior |
| --- | --- | --- |
| `approval_pin_required` | `true` | Set false only when intentionally disabling the PIN gate; authority checks always remain |
| `approval_pin_grace_minutes` | `0` | 0 means every action needs a PIN. Positive values reuse a successful PIN check only for the same staff/session/request/action |
| `web_inactivity_minutes` | `30` | 1–1440 minutes; web reads at session initialization, defaults to 30 on configuration failure |

Web pointer/keyboard activity resets the timeout. Checks also run on resume and
use wall-clock time so a suspended tab cannot silently extend the timeout. The
timestamp persists per Auth session across refresh. Idle logout uses the existing
sign-out flow. This browser guard is not a substitute for backend JWT validation.

`position_delegations` is a new Admin-managed table with owner (`profile_id`),
`delegate_id`, position, optional department, start/end times, and `revoked_at`.
Authority is checked again when acting, even if a PIN was issued earlier. The
owner must still be active and assigned to that position/department. Delegation
Setup screens and queue presentation are a later UI phase.

New approvals and audit entries store actor name/position and, for delegates,
the represented staff name/position. Historical snapshot columns stay null rather
than inventing historical names from today's directory. Changes to staff profiles
do not rewrite saved snapshots.

## Test

1. Request a Verify PIN as Registrar. Test wrong PINs five times, expiry, resending
   before 60 seconds, and successful verification with a replacement PIN.
2. Try using a PIN for another request, action, user or session. All must fail.
   Attempt to read/update `approval_pins` directly, including as Admin: denied.
3. Approve with the current signatory's PIN. Earlier/later offices and wrong
   departments must fail. Reject still requires remarks and no PIN.
4. Issue a delegate PIN, then revoke/expire the delegation or reassign its owner.
   Approval must fail. With a valid delegation, verify both actor and represented
   names/positions are saved, and remain after deactivation/renaming.
5. Confirm with an open hold: denied. Resolve all holds and approve every step;
   then confirm with the Registrar's PIN. Wrong PINs must not create completion.
6. Release with a separate PIN and claimant details. Reject duplicate release,
   noncompleted requests, staff signatories and wrong-action PINs.
7. Leave `approval_pin_required=true` and grace 0 for the normal flow. Test a
   positive grace value and confirm it never crosses requests/actions/sessions.
8. Set web inactivity to 1 minute in a test project and sign in again. Verify
   activity keeps the session alive, idle signs out, refresh preserves elapsed
   time, and returning from a sleeping tab signs out when overdue.

Commands for local verification:

```powershell
flutter analyze
# Isolated local PostgreSQL only:
python supabase/tests/run_schema_checks.py --port 55439
Push-Location supabase/functions
..\..\.dart_tool\deno-editor\deno.exe task check
Pop-Location
```
