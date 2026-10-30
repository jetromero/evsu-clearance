-- Apply after migrations 001-005. Keep signatory access sequential on the server.
begin;

create or replace function clearance_private.can_read_request(p_request_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profiles p
    join public.clearance_requests r on r.id = p_request_id
    where p.id = (select auth.uid()) and p.is_active and not p.must_change_password
      and not clearance_private.is_password_recovery_session()
      and (
        p.role in ('registrar', 'admin') or (
          p.role = 'staff' and r.status = 'in_progress'
          and r.registrar_verified_at is not null
          and not exists (
            select 1 from public.clearance_approvals earlier
            where earlier.request_id = r.id
              and earlier.step_order < r.current_step_order
              and earlier.status <> 'approved'
          )
          and exists (
            select 1 from public.clearance_approvals a
            where a.request_id = r.id and a.step_order = r.current_step_order
              and a.status = 'pending' and a.position_id = p.position_id
              and (not a.is_department_scoped or p.department_id = r.department_id)
          )
        )
      )
  );
$$;

-- Carry the displayed step into the decision. A retry or stale screen cannot
-- accidentally approve/reject a later step, even if the same position recurs.
create function public.review_signatory_clearance_request(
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

revoke all on function public.review_signatory_clearance_request(uuid,integer,text,text) from public, anon, authenticated;
grant execute on function public.review_signatory_clearance_request(uuid,integer,text,text) to authenticated;

commit;
