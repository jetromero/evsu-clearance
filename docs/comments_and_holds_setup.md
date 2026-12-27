# Comments and holds

Run `supabase/migrations/202612220023_comments_and_holds.sql` once in Supabase SQL
Editor as postgres, after migration 022. It commits as one transaction.

The migration renames the existing tables to `hold_types` and `request_holds`,
preserving their IDs, permissions, INC details and audit links. The old names
remain as security-invoker compatibility views. Existing remarks become comments;
legacy descriptions remain available. Backfill sends no notifications.

Before changing anything, the migration stops if an already-completed request
has an unresolved legacy deficiency. Find these records with this read-only query:

```sql
select r.id as request_id, h.id as deficiency_id, r.completed_at
from public.clearance_requests r
join public.request_deficiencies h on h.request_id=r.id
where r.completed_at is not null and h.resolved_at is null;
```

Have the Registrar review any results before correcting them. Do not automatically
resolve holds or revoke completed clearances simply to make the migration run.

Deploy the existing email worker with its new fixed note template:

```powershell
npx.cmd supabase functions deploy send-notifications
```

The existing notification schedule and email secrets are reused. Student notes
queue email only; staff recipients get bell items and generic email/push through
the existing outbox. The text is “A signatory added a note. Open the system to view
it”. The template ignores all comment/hold content.

## RPCs

Call these with a signed-in, active staff JWT; SQL Editor's postgres role has no
staff identity and cannot exercise the authorization flow by itself.

| RPC | Arguments |
| --- | --- |
| `add_request_comment` | `p_request_id`, `p_body`, optional `p_step_id` (approval UUID belonging to this request) |
| `add_request_hold` | `p_request_id`, `p_type_id`, `p_body`, `p_expected_status`; optional `p_subject_code`, `p_subject_title`, `p_term_received`, `p_days_to_comply`, `p_requires_proof` |
| `resolve_request_hold` | `p_hold_id`, `p_resolution_note`, `p_expected_status` |
| `review_signatory_clearance_request` | Existing arguments: `p_request_id`, `p_step_order`, `p_action='approve'`, optional `p_remarks` |

Both existing approval paths keep their current role/step/order checks and allow
open holds. Every final completion path is guarded by a request-table trigger.
Hold creation and completion lock the same request to prevent a race.

Only the hold creator, Registrar or Admin can resolve a hold. The legacy resolve
RPC enforces the same restriction. Resolution requires a nonblank note. INC still
requires subject code, title and term. A deactivated type prevents new holds but
does not prevent resolution. `requires_proof` records the requirement for staff
review; it does not automatically judge whether an uploaded document satisfies it.

An Admin can edit `hold_types` using the existing `code`, `name`,
`requires_academic_details`, and `is_active` columns. `id` is the generated stable
text code. `type_id` on a hold is the generated alias of the retained `type` column.
New type permissions use the existing `deficiency_type_positions` table; grant
the permitted positions there. These preserve the earlier type permission model.

New deadlines are computed from server creation time plus `days_to_comply` (0 to
3650 days). Null means no deadline. Legacy date-only deadlines become the end of
that date in Philippine time. `days_left` rounds remaining partial days up;
negative values indicate overdue holds, and resolved/no-deadline holds return null.

The existing reference-only lookup now includes `comments`, `holds`, and
`qr_eligible`, while retaining `open_deficiencies` for older callers. Staff IDs
are omitted from student comment/hold payloads. RLS allows staff in the saved
request flow and Registrar/Admin to read the tables. Direct client writes are
blocked. Comments can be added after completion; new open holds cannot.

There is no QR issuance table or RPC in the current backend. Completed status is
now impossible with open holds, and lookup reports `qr_eligible=false` while any
hold is open. A future QR issuer must use this same completion/hold rule.

## Test

1. Verify legacy deficiency IDs, INC data, resolution history and audit links are
   preserved. Ensure the migration sends no old-note notifications.
2. Add a comment as a flow signatory before and after their turn. Reject unrelated
   staff, wrong departments, inactive/setup/recovery sessions and anonymous calls.
   Reject a step ID belonging to a different request.
3. Add an INC hold: reject missing subject/title/term. Add a timed hold and one
   without a deadline. Verify computed due time, days left and proof requirement.
4. Confirm another signatory cannot resolve the hold, even using the old RPC.
   Verify creator, Registrar and Admin resolution with a required note; reject a
   second resolution. Deactivate the type and verify existing holds can resolve.
5. Approve all steps while a hold remains open. Final confirmation must fail through
   `confirm_clearance_completion`. The internal `act_on_clearance_request` remains
   unavailable to clients, and its confirmation path has the same database guard.
   No completed state, completion email, or QR eligibility should result.
6. Resolve the last hold, then final-confirm again: completion succeeds. Try
   simultaneous hold creation and confirmation; only a consistent outcome may commit.
7. Check the reference lookup response: comments, open/resolved holds and days left
   are present. Wrong references still fail generically with the existing limits.
8. Check audit entries for comments, hold creation, approval and resolution. Check
   delivered email, push and bell text: no remarks, academic details or hold types.
9. As Admin, create/rename/deactivate hold types and configure position permissions;
   ordinary staff must not be able to edit these options.

Local checks (database checks use an isolated PostgreSQL cluster, never production):

```powershell
python supabase/tests/run_schema_checks.py --port 55439
flutter analyze
Push-Location supabase/functions
..\..\.dart_tool\deno-editor\deno.exe task test
Pop-Location
```
