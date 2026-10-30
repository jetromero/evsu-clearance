-- Registrar verification: preserve atomic decisions and correct Registrar audit labels.
begin;

create or replace function public.act_on_clearance_request(p_request_id uuid, p_action text, p_remarks text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  req public.clearance_requests%rowtype;
  actor public.profiles%rowtype;
  next_step integer;
  final_status text;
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
  if p_action = 'verify' then
    if actor.role <> 'registrar' or req.status <> 'submitted' then
      raise exception 'Only the Registrar can verify a submitted request.';
    end if;
    update public.clearance_requests set status = 'in_progress', registrar_verified_at = now(),
      registrar_verified_by = actor.id, updated_at = now() where id = req.id;
    update public.clearance_approvals set status = 'pending'
      where request_id = req.id and step_order = req.current_step_order;
    insert into public.audit_log(request_id, actor_id, actor_role, action, remarks)
      values (req.id, actor.id, actor.role, 'verified', action_remarks);
  elsif p_action = 'approve' then
    if actor.role <> 'staff' or req.status <> 'in_progress' then
      raise exception 'Only the current signatory can approve this step.';
    end if;
    update public.clearance_approvals set status = 'approved', acted_by = actor.id,
      acted_at = now(), remarks = action_remarks
      where request_id = req.id and step_order = req.current_step_order;
    select min(step_order) into next_step from public.clearance_approvals
      where request_id = req.id and step_order > req.current_step_order;
    update public.clearance_requests set current_step_order = next_step,
      status = case when next_step is null then 'awaiting_final_confirmation' else 'in_progress' end,
      updated_at = now() where id = req.id;
    if next_step is not null then
      update public.clearance_approvals set status = 'pending' where request_id = req.id and step_order = next_step;
    end if;
    insert into public.audit_log(request_id, actor_id, actor_role, action, step_order, remarks)
      values (req.id, actor.id, actor.role, 'approved', req.current_step_order, action_remarks);
  elsif p_action = 'confirm' then
    if actor.role <> 'registrar' or req.status <> 'awaiting_final_confirmation' or exists (
      select 1 from public.clearance_approvals where request_id = req.id and status <> 'approved'
    ) then raise exception 'Only the Registrar can confirm a request after every signatory has approved.'; end if;
    update public.clearance_requests set status = 'completed', completed_at = now(),
      completed_by = actor.id, updated_at = now() where id = req.id;
    insert into public.audit_log(request_id, actor_id, actor_role, action, remarks)
      values (req.id, actor.id, actor.role, 'confirmed', action_remarks);
  else
    if action_remarks is null then raise exception 'Rejection requires remarks.'; end if;
    -- Registrar may reject at verification, during signatories, or at final review.
    -- A staff member can only reach this branch for their own current pending step.
    if req.status = 'in_progress' then
      update public.clearance_approvals set status = 'rejected', acted_by = actor.id,
        acted_at = now(), remarks = action_remarks
        where request_id = req.id and step_order = req.current_step_order;
    end if;
    update public.clearance_requests set status = 'rejected', rejection_stage = case req.status
      when 'submitted' then 'verification' when 'in_progress' then 'signatory'
      else 'final_confirmation' end, rejection_remarks = action_remarks, updated_at = now()
      where id = req.id;
    insert into public.audit_log(request_id, actor_id, actor_role, action, step_order, remarks)
      values (req.id, actor.id, actor.role, 'rejected',
        case when req.status = 'in_progress' then req.current_step_order else null end, action_remarks);
  end if;
  select status into final_status from public.clearance_requests where id = req.id;
  return jsonb_build_object('request_id', req.id, 'status', final_status);
end;
$$;

-- A stale verification screen must never reject a request that has already
-- advanced to a signatory. Keep this check and the decision under one row lock.
create function public.review_submitted_clearance_request(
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
  select status into request_status from public.clearance_requests
    where id = p_request_id for update;
  if not found or request_status <> 'submitted' then
    raise exception 'This request is no longer awaiting verification. Refresh the list.';
  end if;
  return public.act_on_clearance_request(p_request_id, p_action, p_remarks);
end;
$$;

revoke all on function public.review_submitted_clearance_request(uuid,text,text) from public, anon, authenticated;
grant execute on function public.review_submitted_clearance_request(uuid,text,text) to authenticated;

commit;


