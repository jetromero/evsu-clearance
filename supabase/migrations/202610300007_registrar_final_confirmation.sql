-- Apply after migrations 001-006. Final review and completion are Registrar-only.
begin;

create function public.list_registrar_final_requests(p_page integer default 0)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  if clearance_private.actor_role() is distinct from 'registrar' then
    raise exception 'An active Registrar account with a changed password is required.';
  end if;
  if p_page is null or p_page < 0 or p_page > 100000 then
    raise exception 'Choose a valid request page.';
  end if;
  select coalesce(jsonb_agg(page.request order by page.ready_at, page.id), '[]'::jsonb)
    into result
  from (
    select r.id, r.updated_at as ready_at, jsonb_build_object(
      'id', r.id, 'reference_code', r.reference_code,
      'student_name', r.student_name, 'student_id', r.student_id,
      'student_type_code', r.student_type_code,
      'undergraduate_category', r.undergraduate_category,
      'programs', jsonb_build_object('name', p.name),
      'academic_terms', jsonb_build_object('name', t.name),
      'submitted_at', r.submitted_at, 'ready_at', r.updated_at,
      'approval_count', approvals.total
    ) as request
    from public.clearance_requests r
    join public.programs p on p.id = r.program_id
    join public.academic_terms t on t.id = r.academic_term_id
    join lateral (
      select count(*) as total, bool_and(a.status = 'approved') as all_approved
      from public.clearance_approvals a where a.request_id = r.id
    ) approvals on approvals.total > 0 and approvals.all_approved
    where r.status = 'awaiting_final_confirmation'
      and r.registrar_verified_at is not null and r.current_step_order is null
    order by r.updated_at, r.id
    limit 25 offset (p_page::bigint * 25)
  ) page;
  return result;
end;
$$;

create function public.confirm_clearance_completion(p_request_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  req public.clearance_requests%rowtype;
  completed_at_value timestamptz;
begin
  if clearance_private.actor_role() is distinct from 'registrar' then
    raise exception 'An active Registrar account with a changed password is required.';
  end if;
  -- The lock and state check make duplicate taps/concurrent confirmations safe.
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

revoke all on function public.list_registrar_final_requests(integer) from public, anon, authenticated;
revoke all on function public.confirm_clearance_completion(uuid) from public, anon, authenticated;
grant execute on function public.list_registrar_final_requests(integer) to authenticated;
grant execute on function public.confirm_clearance_completion(uuid) to authenticated;

commit;
