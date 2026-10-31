-- Apply after migrations 001-007 (008 is optional for this change).
-- Paste this ENTIRE file into Supabase SQL Editor and Run as database owner.
-- Safe to rerun. No RLS policies, grants, or authorization helpers are changed.
begin;

-- Match the workflow's lock order and keep the backfill consistent with writes.
lock table public.clearance_requests in share row exclusive mode;
alter table public.clearance_approvals
  add column if not exists became_actionable_at timestamptz;

comment on column public.clearance_approvals.became_actionable_at is
  'First time this saved step became pending: Registrar verification for the first step, otherwise the previous saved step approval. Preserved across rejection/resubmission. Historical unknown times remain NULL.';
comment on column public.clearance_approvals.acted_at is
  'Time of the current approve/reject decision. NULL while pending or not reached; resubmission clears it. Earlier decisions remain in audit_log.';

-- acted_at is already enforced for approved/rejected rows by the original
-- schema. Preserve existing values; only recover a missing current decision
-- from a matching audit event if a legacy database has such a gap.
update public.clearance_approvals a
set acted_at = (
  select max(l.occurred_at) from public.audit_log l
  where l.request_id = a.request_id and l.step_order = a.step_order
    and l.action = a.status and l.actor_id = a.acted_by
)
where a.status in ('approved', 'rejected') and a.acted_at is null
  and exists (
    select 1 from public.audit_log l
    where l.request_id = a.request_id and l.step_order = a.step_order
      and l.action = a.status and l.actor_id = a.acted_by
  );

-- Recover the FIRST activation, not a later resubmission. Use the immutable
-- request's saved steps rather than today's configurable clearance_steps.
with activation_times as (
  select a.id, a.acted_at,
    case when previous.id is null then
      coalesce(
        (select min(l.occurred_at) from public.audit_log l
         where l.request_id = a.request_id and l.action = 'verified'),
        r.registrar_verified_at
      )
    else
      coalesce(
        (select min(l.occurred_at) from public.audit_log l
         where l.request_id = a.request_id and l.step_order = previous.step_order
           and l.action = 'approved'),
        case when previous.status = 'approved' then previous.acted_at end
      )
    end as activated_at
  from public.clearance_approvals a
  join public.clearance_requests r on r.id = a.request_id
  left join lateral (
    select p.id, p.step_order, p.status, p.acted_at
    from public.clearance_approvals p
    where p.request_id = a.request_id and p.step_order < a.step_order
    order by p.step_order desc limit 1
  ) previous on true
  where a.became_actionable_at is null and a.status <> 'not_reached'
)
update public.clearance_approvals a
-- Old decisions used transaction-start now(), while audit events used
-- clock_timestamp(). Clamp a reconstructed activation to its recorded decision
-- if those clocks overlap in a transaction, avoiding a negative elapsed time.
set became_actionable_at = case when t.acted_at is null then t.activated_at
  else least(t.activated_at, t.acted_at) end
from activation_times t
where a.id = t.id and t.activated_at is not null;

-- Both existing review RPCs delegate here, so Flutter needs no new write call.
-- CREATE OR REPLACE keeps the existing function's EXECUTE permissions.
create or replace function public.act_on_clearance_request(p_request_id uuid, p_action text, p_remarks text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  req public.clearance_requests%rowtype;
  actor public.profiles%rowtype;
  next_step integer;
  final_status text;
  action_at timestamptz;
  action_remarks text := nullif(btrim(p_remarks), '');
begin
  select * into actor from public.profiles
  where id = (select auth.uid()) and is_active and not must_change_password;
  if not found or actor.role not in ('staff','registrar') then
    raise exception 'An active signatory or Registrar account with a changed password is required.';
  end if;
  if p_action is null or p_action not in ('verify','approve','reject','confirm') then
    raise exception 'Unknown action.';
  end if;
  if length(action_remarks) > 2000 then raise exception 'Remarks must not exceed 2000 characters.'; end if;
  select * into req from public.clearance_requests where id = p_request_id for update;
  if not found or not clearance_private.can_read_request(req.id) then
    raise exception 'Request unavailable.';
  end if;
  if req.status not in ('submitted','in_progress','awaiting_final_confirmation') then
    raise exception 'This request is not awaiting an action.';
  end if;
  -- Capture once AFTER the row lock. A transaction that waited for another
  -- decision must not record its earlier transaction-start time as this action.
  action_at := clock_timestamp();
  if p_action = 'verify' then
    if actor.role <> 'registrar' or req.status <> 'submitted' then
      raise exception 'Only the Registrar can verify a submitted request.';
    end if;
    update public.clearance_requests set status = 'in_progress', registrar_verified_at = action_at,
      registrar_verified_by = actor.id, updated_at = action_at where id = req.id;
    update public.clearance_approvals set status = 'pending',
      became_actionable_at = coalesce(became_actionable_at, action_at)
      where request_id = req.id and step_order = req.current_step_order;
    insert into public.audit_log(request_id, actor_id, actor_role, action, remarks, occurred_at)
      values (req.id, actor.id, actor.role, 'verified', action_remarks, action_at);
  elsif p_action = 'approve' then
    if actor.role <> 'staff' or req.status <> 'in_progress' then
      raise exception 'Only the current signatory can approve this step.';
    end if;
    update public.clearance_approvals set status = 'approved', acted_by = actor.id,
      acted_at = action_at, remarks = action_remarks
      where request_id = req.id and step_order = req.current_step_order;
    select min(step_order) into next_step from public.clearance_approvals
      where request_id = req.id and step_order > req.current_step_order;
    update public.clearance_requests set current_step_order = next_step,
      status = case when next_step is null then 'awaiting_final_confirmation' else 'in_progress' end,
      updated_at = action_at where id = req.id;
    if next_step is not null then
      update public.clearance_approvals set status = 'pending',
        became_actionable_at = coalesce(became_actionable_at, action_at)
        where request_id = req.id and step_order = next_step;
    end if;
    insert into public.audit_log(request_id, actor_id, actor_role, action, step_order, remarks, occurred_at)
      values (req.id, actor.id, actor.role, 'approved', req.current_step_order, action_remarks, action_at);
  elsif p_action = 'confirm' then
    if actor.role <> 'registrar' or req.status <> 'awaiting_final_confirmation' or exists (
      select 1 from public.clearance_approvals where request_id = req.id and status <> 'approved'
    ) then raise exception 'Only the Registrar can confirm a request after every signatory has approved.'; end if;
    update public.clearance_requests set status = 'completed', completed_at = action_at,
      completed_by = actor.id, updated_at = action_at where id = req.id;
    insert into public.audit_log(request_id, actor_id, actor_role, action, remarks, occurred_at)
      values (req.id, actor.id, actor.role, 'confirmed', action_remarks, action_at);
  else
    if action_remarks is null then raise exception 'Rejection requires remarks.'; end if;
    -- Registrar may reject at verification, during signatories, or at final review.
    -- A staff member can only reach this branch for their own current pending step.
    if req.status = 'in_progress' then
      update public.clearance_approvals set status = 'rejected', acted_by = actor.id,
        acted_at = action_at, remarks = action_remarks
        where request_id = req.id and step_order = req.current_step_order;
    end if;
    update public.clearance_requests set status = 'rejected', rejection_stage = case req.status
      when 'submitted' then 'verification' when 'in_progress' then 'signatory'
      else 'final_confirmation' end, rejection_remarks = action_remarks, updated_at = action_at
      where id = req.id;
    insert into public.audit_log(request_id, actor_id, actor_role, action, step_order, remarks, occurred_at)
      values (req.id, actor.id, actor.role, 'rejected',
        case when req.status = 'in_progress' then req.current_step_order else null end, action_remarks, action_at);
  end if;
  select status into final_status from public.clearance_requests where id = req.id;
  return jsonb_build_object('request_id', req.id, 'status', final_status);
end;
$$;

-- resubmit_clearance_request already clears acted_at/acted_by when reopening
-- a rejected step. It leaves became_actionable_at (and earlier steps) intact.
commit;
