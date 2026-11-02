-- Apply after migrations 001-010. Safe to rerun; existing requests are retained.
begin;

-- A replaced signatory keeps their account and history, with no approval authority
-- until assigned again. Account creation still requires a position in the Edge Function.
alter table public.profiles drop constraint if exists profiles_check;
revoke update(position_id, department_id) on public.profiles from authenticated;

create or replace function public.reassign_position(
  p_position_id uuid, p_staff_id uuid, p_department_id uuid default null
)
returns void language plpgsql security definer set search_path = '' as $$
declare
  office public.positions%rowtype;
  replacement public.profiles%rowtype;
begin
  if clearance_private.actor_role() is distinct from 'admin' then
    raise exception 'An active Admin account is required.';
  end if;
  perform 1 from public.profiles where id = (select auth.uid())
    and role = 'admin' and is_active and not must_change_password for share;
  if not found then raise exception 'An active Admin account is required.'; end if;
  -- Serialize handovers, including two offices being moved to the same person.
  perform pg_advisory_xact_lock(20261102, 11);
  select * into office from public.positions where id = p_position_id and is_active for share;
  if not found then raise exception 'Choose an active position.'; end if;
  if office.is_department_scoped then
    perform 1 from public.departments where id = p_department_id and is_active for share;
    if not found then raise exception 'Choose an active department.'; end if;
  elsif p_department_id is not null then
    raise exception 'This position applies to the whole campus.';
  end if;
  -- Use the same profile locks as clearance decisions. No request history is edited.
  perform 1 from public.profiles
    where id = p_staff_id or (role = 'staff' and position_id = office.id
      and (not office.is_department_scoped or department_id = p_department_id))
    order by id for update;
  select * into replacement from public.profiles where id = p_staff_id;
  if not found or replacement.role <> 'staff' or not replacement.is_active
    or replacement.must_change_password then
    raise exception 'Choose an active signatory who has finished password setup.';
  end if;
  update public.profiles set position_id = null
    where role = 'staff' and position_id = office.id and id <> replacement.id
      and (not office.is_department_scoped or department_id = p_department_id);
  update public.profiles set position_id = office.id,
    department_id = case when office.is_department_scoped then p_department_id else department_id end
    where id = replacement.id;
end;
$$;
revoke all on function public.reassign_position(uuid,uuid,uuid) from public, anon, authenticated;
grant execute on function public.reassign_position(uuid,uuid,uuid) to authenticated;

create or replace function public.get_student_clearance_history(p_student_id text, p_birthdate date)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  if p_student_id is null or length(btrim(p_student_id)) not between 3 and 40 or p_birthdate is null then
    return jsonb_build_object('requests', '[]'::jsonb);
  end if;
  if not clearance_private.allow_student_lookup(p_student_id) then
    return jsonb_build_object('requests', '[]'::jsonb, 'temporarily_unavailable', true);
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'request_id', r.id, 'reference_code', r.reference_code, 'status', r.status,
    'student_type', r.student_type_code, 'undergraduate_category', r.undergraduate_category,
    'program_id', r.program_id, 'program', p.name, 'academic_term', t.name, 'submitted_at', r.submitted_at,
    'registrar_verified_at', r.registrar_verified_at, 'completed_at', r.completed_at,
    'current_step_order', r.current_step_order, 'rejection_stage', r.rejection_stage,
    'rejection_remarks', r.rejection_remarks,
    'steps', (select coalesce(jsonb_agg(jsonb_build_object(
      'step_order', a.step_order, 'position', a.position_name, 'status', a.status,
      'acted_at', a.acted_at, 'remarks', a.remarks
    ) order by a.step_order), '[]'::jsonb) from public.clearance_approvals a where a.request_id = r.id),
    'history', (select coalesce(jsonb_agg(jsonb_build_object(
      'actor_role', l.actor_role, 'action', l.action, 'step_order', l.step_order, 'remarks', l.remarks, 'occurred_at', l.occurred_at
    ) order by l.occurred_at, l.id), '[]'::jsonb) from public.audit_log l where l.request_id = r.id)
  ) order by r.submitted_at desc), '[]'::jsonb) into result
  from public.clearance_requests r
  join public.programs p on p.id = r.program_id
  join public.academic_terms t on t.id = r.academic_term_id
  where r.student_id = upper(btrim(p_student_id)) and r.birthdate = p_birthdate;
  return jsonb_build_object('requests', result);
end;
$$;


-- Every successful decision and its audit entry commit together.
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


commit;
