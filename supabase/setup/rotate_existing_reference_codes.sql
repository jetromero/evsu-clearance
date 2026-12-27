-- ONE manual migration for Supabase SQL Editor (postgres role), after 019.
-- Kept outside migrations/ because its default ending intentionally rolls back.
-- A: Select through END PREVIEW and Run for a strictly read-only report.
-- B: Run this WHOLE file for a rehearsal. Nothing is saved (including the column).
-- C: To save, change ONLY the final ROLLBACK to COMMIT and run the WHOLE file.
-- Replace the previous editor contents with this file; do not run only its footer.
-- Run during a quiet period; pause notification delivery and let workers finish.
-- Existing sent emails/downloaded QR codes cannot be rewritten. After commit,
-- students need their new code (available through verified-email recovery).
-- Every existing request is rotated once, even if it already has 12 characters.
-- Reruns skip rows with a saved legacy code; requests added later are new targets.

-- A. Read-only preview: no complete reference numbers or student data returned.
begin transaction isolation level repeatable read read only;
-- This raises an error for a restricted role instead of silently omitting rows.
set local row_security = off;
with targets as (
  select id, reference_code
  from public.clearance_requests r
  -- Works both before the column exists and after a committed run.
  where to_jsonb(r)->>'legacy_reference_code' is null
), examples as (
  select left(reference_code, 7) || '...' || right(reference_code, 2) as masked_code
  from targets order by id limit 5
)
select
  (select count(*) from public.clearance_requests) as total_requests,
  (select count(*) from targets) as requests_to_change,
  (select count(*) from public.clearance_requests) -
    (select count(*) from targets) as already_migrated,
  coalesce((select jsonb_agg(masked_code) from examples), '[]'::jsonb) as masked_examples;
rollback;
-- END PREVIEW

-- B. All changes below are atomic. A failure aborts the whole change.
begin;
set local lock_timeout = '10s';
set local statement_timeout = '120s';
set local row_security = off;
-- Keep setup, snapshots, changes and checks in ONE statement. No temporary table
-- or state from a previous SQL Editor execution is needed.
do $rotation$
declare
  item record;
  candidate text;
  allocated boolean;
  original_requests jsonb;
  updated_request jsonb;
  masked_examples jsonb := '[]'::jsonb;
begin
  -- Freeze submissions/reference changes and outbox claims during the operation.
  -- A lock timeout is safe: rerun later instead of waiting indefinitely.
  lock table public.clearance_requests, public.notification_log in access exclusive mode;

  if to_regprocedure('clearance_private.generate_reference_code()') is null
     or to_regprocedure('public.student_lookup_reference(text,text,text)') is null then
    raise exception 'Apply migration 019 (student email identity) first.';
  end if;
  -- Related records in this project reference the immutable request UUID.
  -- Stop if a different deployed schema has a foreign key to the public code.
  if exists (
    select 1 from pg_catalog.pg_constraint c
    join pg_catalog.pg_attribute a on a.attrelid = c.confrelid
      and a.attnum = any(c.confkey)
    where c.contype = 'f' and c.confrelid = 'public.clearance_requests'::regclass
      and a.attname = 'reference_code'
  ) then
    raise exception 'A foreign key references reference_code. Review that dependency before rotating.';
  end if;
  alter table public.clearance_requests add column if not exists legacy_reference_code text;
  comment on column public.clearance_requests.legacy_reference_code is
    'Original reference before manual rotation; historical record only. Never a lookup alias.';
  -- No new API grants, lookup functions, RLS policies or generators are changed.
  -- Migration 019 already provides this index; retain case-insensitive uniqueness.
  create unique index if not exists request_reference_case_insensitive
    on public.clearance_requests(upper(reference_code));

  -- Local variables last for this block only; full codes are never printed.
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', r.id, 'old_code', r.reference_code,
    'unchanged_fields', to_jsonb(r) - 'reference_code' - 'legacy_reference_code'
  ) order by r.id), '[]'::jsonb)
  into original_requests
  from public.clearance_requests r where r.legacy_reference_code is null;

  -- A leased email may already be in a worker's memory, outside this transaction.
  if exists (
    select 1 from public.notification_log n
    join public.clearance_requests r on r.id = n.request_id
    where n.channel = 'email' and n.profile_id is null
      and r.legacy_reference_code is null
      and n.status in ('queued', 'failed') and n.lease_until > clock_timestamp()
  ) then
    raise exception 'Notification delivery is in progress. Pause the sender, let workers finish, then rerun.';
  end if;

  for item in
    select * from jsonb_to_recordset(original_requests)
      as originals(id uuid, old_code text, unchanged_fields jsonb)
    order by id
  loop
    allocated := false;
    for attempt in 1..100 loop
      candidate := clearance_private.generate_reference_code();
      if candidate is null or candidate !~ '^EVSU-([23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{4}-){2}[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{4}$' then
        raise exception 'The installed reference generator is not the 12-character version from migration 019.';
      end if;
      -- Avoid all current codes and all saved legacy codes. Earlier candidates
      -- in this block are already stored as current codes, so they are checked too.
      -- Even an old, already-valid 12-character code must never become an alias
      -- for another request. The table lock prevents concurrent allocations.
      if not exists (
        select 1 from public.clearance_requests r
        where upper(r.reference_code) = candidate
          or upper(r.legacy_reference_code) = candidate
      ) then
        allocated := true;
        exit;
      end if;
    end loop;
    if not allocated then
      raise exception 'Could not allocate a unique reference after 100 attempts. No changes will be saved.';
    end if;

    -- Update the existing row: never delete/reinsert it or change its UUID.
    -- Approvals, attachments, comments, bell items and audit records keep their IDs
    -- and request links. Status, timestamps, consent and Storage paths stay intact.
    update public.clearance_requests r
    set legacy_reference_code = item.old_code, reference_code = candidate
    where r.id = item.id
    returning to_jsonb(r) into updated_request;
    if not found or updated_request->>'reference_code' is distinct from candidate then
      raise exception 'A request reference changed unexpectedly. No changes will be saved.';
    end if;

    -- Only unsent student email snapshots need the new reference. Keep IDs,
    -- deduplication keys, delivery status and every other event field unchanged.
    -- Sent emails remain historical records; this does not enqueue/resend anything.
    update public.notification_log n
    set student_email = jsonb_set(n.student_email, '{reference}', to_jsonb(candidate))
    where n.request_id = item.id and n.profile_id is null and n.channel = 'email'
      and n.status in ('queued', 'failed')
      and jsonb_typeof(n.student_email) = 'object'
      and n.student_email->>'reference' is distinct from candidate;

    if jsonb_array_length(masked_examples) < 5 then
      masked_examples := masked_examples || jsonb_build_array(jsonb_build_object(
        'old', left(item.old_code, 7) || '...' || right(item.old_code, 2),
        'new', left(candidate, 9) || '-****-' || right(candidate, 4)
      ));
    end if;
  end loop;

  -- Assertions run before either COMMIT or ROLLBACK. No partial success.
  if exists (
    select 1 from jsonb_to_recordset(original_requests)
      as m(id uuid, old_code text, unchanged_fields jsonb)
    left join public.clearance_requests r on r.id = m.id
    where r.id is null or r.reference_code = m.old_code
      or r.legacy_reference_code is distinct from m.old_code
      or (to_jsonb(r) - 'reference_code' - 'legacy_reference_code')
           is distinct from m.unchanged_fields
  ) then
    raise exception 'A request ID, saved reference, or unrelated request field changed unexpectedly.';
  end if;
  if exists (
    select 1 from public.clearance_requests
    where reference_code !~ '^EVSU-([23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{4}-){2}[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{4}$'
  ) or exists (
    select 1 from public.clearance_requests group by upper(reference_code) having count(*) > 1
  ) then
    raise exception 'Reference format or case-insensitive uniqueness check failed.';
  end if;
  if exists (
    select 1 from public.clearance_requests current_request
    join public.clearance_requests old_request
      on upper(current_request.reference_code) = upper(old_request.legacy_reference_code)
  ) then
    raise exception 'A legacy reference is still an active reference. No changes will be saved.';
  end if;
  set constraints all immediate;

  -- Only the masked report leaves this block. A transaction-local setting lets
  -- the next SELECT display it without querying a temporary table or new column.
  perform set_config('evsu.reference_rotation_report', jsonb_build_object(
    'requests_rotated_in_transaction', jsonb_array_length(original_requests),
    'result', 'Checks passed; persistence depends on the final ROLLBACK or COMMIT.',
    'masked_examples', masked_examples
  )::text, true);
end;
$rotation$;

-- One result row, with masked before/after examples (never usable credentials).
select report.requests_rotated_in_transaction,
  coalesce(report.result, 'No report in this transaction. Run the whole migration file.') as result,
  report.masked_examples
from jsonb_to_record(
  nullif(current_setting('evsu.reference_rotation_report', true), '')::jsonb
) as report(requests_rotated_in_transaction bigint, result text, masked_examples jsonb);

-- DEFAULT: rehearsal only. To save, replace this final line with COMMIT;
rollback;
