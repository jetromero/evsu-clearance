# Signatory timestamps

## What was already present

`clearance_approvals.acted_at` already existed. The shared
`act_on_clearance_request` database function sets it on approval or rejection.
`resubmit_clearance_request` clears it when a rejected signatory step reopens.
The app's Registrar and staff review functions both call that shared workflow.

`became_actionable_at` was missing from the schema and workflow.

## Apply one migration

1. Open `supabase/migrations/202610310009_approval_timestamps.sql`.
2. Copy the entire file, including `begin;` and `commit;`.
3. In your Supabase project's **SQL Editor**, create a new query, paste it, and
   click **Run** with the default database-owner connection.

Apply this to the existing database with migrations 001–007 already installed.
It does not depend on analytics migration 008. It is safe to rerun. An error
rolls back the entire migration.

The file adds the column, backfills existing rows, and updates the shared SQL
workflow in one transaction. Existing Flutter RPC calls automatically use it.
No new screens or Flutter changes are needed. It does not change RLS policies,
table grants, RPC permissions, or authorization helpers.

## Timestamp meaning

| Step state | `became_actionable_at` | `acted_at` |
| --- | --- | --- |
| Not reached | Empty | Empty |
| First signatory pending | Registrar verification time | Empty |
| Later signatory pending | Previous saved step's approval time | Empty |
| Approved or rejected | Original actionable time | Current decision time |
| Reopened after rejection | Original actionable time preserved | Empty until the next decision |

Times are stored as `timestamptz` using the database clock. A decision and the
next step's activation use exactly the same instant, also saved in the audit log.
The clock is read after acquiring the request lock so a waiting transaction does
not record its earlier start time as the decision time.

The first actionable time includes any later student correction/resubmission
period. It is not a measure of staff-only working time. Earlier rejection and
resubmission events remain in `audit_log`.

## Existing records

The backfill reads the first `verified` audit event for the first saved step and
the previous saved step's `approved` event for later steps. It falls back to
`registrar_verified_at` or the previous approved row's `acted_at` when the audit
event is absent. It uses each request's saved step order, not today's flow settings.

Existing `acted_at` values are preserved. Pending rows never regain an old
rejection timestamp. A missing current decision time is recovered only when a
matching decision/actor audit event exists. Existing schema constraints already
require this timestamp on approved/rejected rows, so that repair normally does
nothing.

Some old audit events used a slightly later clock than the corresponding
decision timestamp. If necessary, the backfill caps activation at the row's
recorded decision time to avoid a negative duration. Unreached steps and reached
steps without reliable historical evidence keep an empty actionable time.

## Test on your phone and in SQL Editor

Run the existing app:

```powershell
flutter analyze
flutter devices
flutter run -d DEVICE_ID
```

Replace `DEVICE_ID` with the device ID from `flutter devices`.

Submit a new test request and use its reference code in this read-only query.
Re-run the query after each action below:

```sql
select r.reference_code, a.step_order, a.position_name, a.status,
       a.became_actionable_at, a.acted_at
from public.clearance_requests r
join public.clearance_approvals a on a.request_id = r.id
where r.reference_code = 'PASTE-TEST-REFERENCE-HERE'
order by a.step_order;
```

1. **Before verification:** both timestamps are empty on every step.
2. **Registrar verifies:** only the first signatory receives an actionable time;
   its decision time stays empty.
3. **First signatory approves:** its `acted_at` fills in. The next signatory's
   `became_actionable_at` equals that exact time. Later steps stay empty.
4. **Current signatory rejects:** its decision time fills in, while the next step
   remains unreached with empty timestamps.
5. **Student resubmits:** the rejecting step becomes pending, keeps its original
   actionable time, and clears its decision time. Earlier approvals stay intact.
6. **Approve again and finish:** the reopened step receives a new decision time.
   Registrar final confirmation preserves all signatory timestamps.
7. **Inspect an older completed request:** reached steps should have backfilled
   actionable times where evidence exists; existing decision times remain intact.

The automated database harness checks these cases, backfill fallbacks, reruns,
unchanged audit history, and exact equality of RLS policies and permissions:

```powershell
python -u supabase/tests/run_schema_checks.py --port YOUR_ISOLATED_TEST_PORT
```

Use an isolated local PostgreSQL cluster for that harness, never a live project.
