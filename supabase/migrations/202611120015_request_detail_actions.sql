-- Apply once after migrations 001-014. Safe to rerun; no request data is rewritten.
-- Restrict Registrar rejection to verification/final confirmation. All decisions
-- lock and validate before mutation; failed transactions leave no audit/notifications.
begin;

-- RLS continues to govern reads. No client may bypass the guarded decision RPCs.
alter table public.clearance_requests enable row level security;
alter table public.clearance_approvals enable row level security;
alter table public.audit_log enable row level security;
revoke insert, update, delete on public.clearance_requests, public.clearance_approvals,
  public.audit_log from anon, authenticated;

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
  where id = (select auth.uid()) and is_active and not must_change_password for share;
  if not found or actor.role not in ('staff','registrar')
    or clearance_private.is_password_recovery_session() then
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
  -- Authorize the transition explicitly, independently of SELECT/RLS visibility.
  if actor.role = 'registrar' and p_action = 'reject'
    and req.status not in ('submitted', 'awaiting_final_confirmation') then
    raise exception 'The Registrar can reject only requests awaiting verification or final confirmation.';
  end if;
  if actor.role = 'staff' then
    if p_action not in ('approve', 'reject') or req.status <> 'in_progress'
      or req.registrar_verified_at is null or not exists (
        select 1 from public.clearance_approvals a
        where a.request_id = req.id and a.step_order = req.current_step_order
          and a.status = 'pending' and a.position_id = actor.position_id
          and (not a.is_department_scoped or actor.department_id = req.department_id)
      ) or exists (
        select 1 from public.clearance_approvals a where a.request_id = req.id
          and a.step_order < req.current_step_order and a.status <> 'approved'
      ) then
      raise exception 'This request is no longer pending for your position. Refresh the list.';
    end if;
  end if;
  -- Capture once AFTER the row lock. A transaction that waited for another
  -- decision must not record its earlier transaction-start time as this action.
  action_at := clock_timestamp();
  if p_action = 'verify' then
    if actor.role <> 'registrar' or req.status <> 'submitted' then
      raise exception 'Only the Registrar can verify a submitted request.';
    end if;
    if not exists (
      select 1 from public.clearance_approvals where request_id = req.id
        and step_order = req.current_step_order and status = 'not_reached'
    ) or exists (
      select 1 from public.clearance_approvals where request_id = req.id and status <> 'not_reached'
    ) then raise exception 'This request is not ready for verification. Refresh the list.'; end if;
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
    if actor.role <> 'registrar' or req.status <> 'awaiting_final_confirmation'
      or req.registrar_verified_at is null or req.current_step_order is not null
      or not exists (select 1 from public.clearance_approvals where request_id = req.id)
      or exists (
      select 1 from public.clearance_approvals where request_id = req.id and status <> 'approved'
    ) then raise exception 'Only the Registrar can confirm a request after every signatory has approved.'; end if;
    update public.clearance_requests set status = 'completed', completed_at = action_at,
      completed_by = actor.id, updated_at = action_at where id = req.id;
    insert into public.audit_log(request_id, actor_id, actor_role, action, remarks, occurred_at)
      values (req.id, actor.id, actor.role, 'confirmed', action_remarks, action_at);
  else
    if action_remarks is null then raise exception 'Rejection requires remarks.'; end if;
    -- Registrar rejects only at verification or final review.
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



create or replace function public.reject_reviewed_clearance_request(
  p_request_id uuid, p_expected_status text, p_expected_step integer,
  p_remarks text
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare req public.clearance_requests%rowtype;
begin
  if clearance_private.actor_role() is distinct from 'registrar' then
    raise exception 'An active Registrar account with a changed password is required.';
  end if;
  if p_expected_status is null or p_expected_status not in
    ('submitted', 'awaiting_final_confirmation') then
    raise exception 'The Registrar can reject only requests awaiting verification or final confirmation.';
  end if;
  -- Match the action engine's profile-before-request lock order.
  perform 1 from public.profiles where id = auth.uid() and is_active
    and not must_change_password and role = 'registrar' for share;
  if not found then raise exception 'An active Registrar account is required.'; end if;
  select * into req from public.clearance_requests where id = p_request_id for update;
  if not found or req.status is distinct from p_expected_status
    or (req.status = 'in_progress' and req.current_step_order is distinct from p_expected_step) then
    raise exception 'This request has changed. Refresh the list before rejecting it.';
  end if;
  return public.act_on_clearance_request(req.id, 'reject', p_remarks);
end;
$$;
revoke all on function public.reject_reviewed_clearance_request(uuid,text,integer,text)
  from public, anon, authenticated;
grant execute on function public.reject_reviewed_clearance_request(uuid,text,integer,text)
  to authenticated;


create or replace function public.review_submitted_clearance_request(
  p_request_id uuid, p_action text, p_remarks text default null
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare request_status text;
begin
  if clearance_private.actor_role() is distinct from 'registrar' then
    raise exception 'An active Registrar account with a changed password is required.';
  end if;
  if p_action is null or p_action not in ('verify', 'reject') then
    raise exception 'Choose Verify or Reject.';
  end if;
  -- Match the action engine's profile-before-request lock order.
  perform 1 from public.profiles where id = auth.uid() and is_active
    and not must_change_password for share;
  if not found then raise exception 'An active account with a changed password is required.'; end if;
  select status into request_status from public.clearance_requests
    where id = p_request_id for update;
  if not found or request_status <> 'submitted' then
    raise exception 'This request is no longer awaiting verification. Refresh the list.';
  end if;
  return public.act_on_clearance_request(p_request_id, p_action, p_remarks);
end;
$$;

create or replace function public.review_signatory_clearance_request(
  p_request_id uuid, p_step_order integer, p_action text, p_remarks text default null
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare req public.clearance_requests%rowtype;
begin
  if clearance_private.actor_role() is distinct from 'staff' then
    raise exception 'An active signatory account with a changed password is required.';
  end if;
  if p_action is null or p_action not in ('approve', 'reject') then
    raise exception 'Choose Approve or Reject.';
  end if;
  -- Match the action engine's profile-before-request lock order.
  perform 1 from public.profiles where id = auth.uid() and is_active
    and not must_change_password for share;
  if not found then raise exception 'An active account with a changed password is required.'; end if;
  select * into req from public.clearance_requests where id = p_request_id for update;
  if not found or req.status <> 'in_progress'
    or req.current_step_order is distinct from p_step_order
    or not clearance_private.can_read_request(req.id) then
    raise exception 'This request is no longer pending for your position. Refresh the list.';
  end if;
  -- Existing workflow atomically saves remarks, writes the audit, and advances
  -- the next saved step, or marks awaiting_final_confirmation after the last.
  return public.act_on_clearance_request(p_request_id, p_action, p_remarks);
end;
$$;

create or replace function public.confirm_clearance_completion(p_request_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  req public.clearance_requests%rowtype;
  completed_at_value timestamptz;
begin
  if clearance_private.actor_role() is distinct from 'registrar' then
    raise exception 'An active Registrar account with a changed password is required.';
  end if;
  -- The lock and state check make duplicate taps/concurrent confirmations safe.
  -- Match the action engine's profile-before-request lock order.
  perform 1 from public.profiles where id = auth.uid() and is_active
    and not must_change_password for share;
  if not found then raise exception 'An active account with a changed password is required.'; end if;
  select * into req from public.clearance_requests where id = p_request_id for update;
  if not found or req.status <> 'awaiting_final_confirmation'
    or req.registrar_verified_at is null or req.current_step_order is not null
    or not exists (select 1 from public.clearance_approvals where request_id = req.id)
    or exists (select 1 from public.clearance_approvals where request_id = req.id and status <> 'approved') then
    raise exception 'This request is not ready for final confirmation. Refresh the list.';
  end if;
  -- Reuse the workflow transaction to record Completed, its server timestamp,
  -- the Registrar's identity, and the audit event. The student RPC reads it.
  perform public.act_on_clearance_request(req.id, 'confirm');
  select completed_at into completed_at_value from public.clearance_requests where id = req.id;
  return jsonb_build_object('request_id', req.id, 'status', 'completed', 'completed_at', completed_at_value);
end;
$$;


-- Details are fetched only after a staff member opens a request. Birthdate/email
-- remain unavailable through direct SELECT and to signatories/anonymous clients.
create or replace function public.get_executive_request_detail(p_request_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  if clearance_private.actor_role() is null
    or clearance_private.actor_role() not in ('admin', 'registrar') then
    raise exception 'An active Admin or Registrar account with a changed password is required.';
  end if;
  select jsonb_build_object(
    'id', r.id, 'reference_code', r.reference_code,
    'student_name', r.student_name, 'student_id', r.student_id,
    'birthdate', r.birthdate, 'email', r.email,
    'student_type_code', r.student_type_code, 'undergraduate_category', r.undergraduate_category,
    'status', r.status, 'current_step_order', r.current_step_order,
    'submitted_at', r.submitted_at, 'registrar_verified_at', r.registrar_verified_at,
    'completed_at', r.completed_at, 'rejection_stage', r.rejection_stage,
    'rejection_remarks', r.rejection_remarks,
    'programs', jsonb_build_object('name', p.name),
    'academic_terms', jsonb_build_object('name', t.name),
    'rejecting_office', case when r.status = 'rejected' then
      case when rejection.actor_role = 'registrar' then 'Registrar'
        else rejected_step.position_name end end,
    'rejected_at', case when r.status = 'rejected' then rejection.occurred_at end,
    'clearance_approvals', (select coalesce(jsonb_agg(jsonb_build_object(
      'step_order', a.step_order, 'position_name', a.position_name,
      'status', a.status, 'acted_at', a.acted_at, 'remarks', a.remarks
    ) order by a.step_order), '[]'::jsonb)
      from public.clearance_approvals a where a.request_id = r.id)
  ) into result
  from public.clearance_requests r
  join public.programs p on p.id = r.program_id
  join public.academic_terms t on t.id = r.academic_term_id
  left join lateral (
    select actor_role, step_order, occurred_at from public.audit_log
    where request_id = r.id and action = 'rejected'
    order by occurred_at desc, id desc limit 1
  ) rejection on true
  left join public.clearance_approvals rejected_step
    on rejected_step.request_id = r.id and rejected_step.step_order = rejection.step_order
  where r.id = p_request_id;
  return result;
end;
$$;
revoke all on function public.get_executive_request_detail(uuid) from public, anon, authenticated;
grant execute on function public.get_executive_request_detail(uuid) to authenticated;
-- Keep the internal engine inaccessible even when this migration is rerun.
revoke execute on function public.act_on_clearance_request(uuid,text,text) from public, anon, authenticated;

commit;
