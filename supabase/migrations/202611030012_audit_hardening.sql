-- Apply after 001-011. Preserves existing requests, approvals and audit entries.
begin;

-- RLS chooses rows; column privileges also keep device tokens server-only.
-- Birthdates are student lookup credentials. Signatories need neither those
-- nor contact addresses; the Registrar's guarded RPCs below supply them.
-- Removing only a column grant would leave the old table-wide SELECT in force.
revoke select on public.clearance_requests from authenticated;
revoke select(device_push_token, birthdate, email) on public.clearance_requests from authenticated;
grant select (
  id, reference_code, student_id, student_name, program_id,
  department_id, academic_term_id, student_type_code, undergraduate_category,
  status, current_step_order, rejection_stage, rejection_remarks,
  privacy_consent, privacy_notice_version, consented_at, registrar_verified_at,
  registrar_verified_by, completed_at, completed_by, submitted_at, updated_at,
  resubmission_count
) on public.clearance_requests to authenticated;

create or replace function public.get_registrar_review_request(
  p_request_id uuid, p_expected_status text, p_expected_step integer default null
)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  if clearance_private.actor_role() is distinct from 'registrar' then
    raise exception 'An active Registrar account with a changed password is required.';
  end if;
  select jsonb_build_object(
    'id', r.id, 'reference_code', r.reference_code, 'student_id', r.student_id,
    'student_name', r.student_name, 'birthdate', r.birthdate, 'email', r.email,
    'student_type_code', r.student_type_code, 'undergraduate_category', r.undergraduate_category,
    'submitted_at', r.submitted_at, 'programs', jsonb_build_object('name', p.name),
    'academic_terms', jsonb_build_object('name', t.name)
  ) into result
  from public.clearance_requests r
  join public.programs p on p.id = r.program_id
  join public.academic_terms t on t.id = r.academic_term_id
  where r.id = p_request_id and r.status = p_expected_status
    and r.status in ('submitted', 'in_progress', 'awaiting_final_confirmation')
    and (r.status <> 'in_progress' or r.current_step_order = p_expected_step);
  return result;
end;
$$;

create or replace function public.list_registrar_verification_requests(p_page integer default 0)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  if clearance_private.actor_role() is distinct from 'registrar' then
    raise exception 'An active Registrar account with a changed password is required.';
  end if;
  if p_page is null or p_page < 0 or p_page > 100000 then
    raise exception 'Choose a valid request page.';
  end if;
  select coalesce(jsonb_agg(public.get_registrar_review_request(page.id, 'submitted')
    order by page.submitted_at, page.id), '[]'::jsonb) into result
  from (select id, submitted_at from public.clearance_requests where status = 'submitted'
        order by submitted_at, id limit 25 offset (p_page::bigint * 25)) page;
  return result;
end;
$$;
revoke all on function public.get_registrar_review_request(uuid,text,integer),
  public.list_registrar_verification_requests(integer) from public, anon, authenticated;
grant execute on function public.get_registrar_review_request(uuid,text,integer),
  public.list_registrar_verification_requests(integer) to authenticated;

-- Clients must use the review RPCs, which check the stage/step they displayed.
-- Those SECURITY DEFINER wrappers still call this internal workflow as owner.
revoke execute on function public.act_on_clearance_request(uuid,text,text)
  from public, anon, authenticated;

-- Registrar rejection is available at verification, a signatory step, and final
-- review. A stale screen must not reject a request that has advanced since then.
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
    ('submitted', 'in_progress', 'awaiting_final_confirmation') then
    raise exception 'Choose a request that is awaiting review.';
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

commit;
