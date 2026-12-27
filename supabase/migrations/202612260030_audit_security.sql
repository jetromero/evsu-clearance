-- Apply once after 029. Audit corrections; no existing decisions are rewritten.
begin;

-- Recovery/invite sessions may read their own profile, but may not turn off PINs
-- or change any other administrative setting through the REST table endpoint.
drop policy admin_settings on public.app_settings;
create policy admin_settings on public.app_settings for all to authenticated
  using (clearance_private.actor_role()='admin')
  with check (clearance_private.actor_role()='admin');

-- Protect private photos even if an unrelated bucket adds a broad permissive
-- Storage policy later. A replacement must still be a new, own JPEG object.
create policy staff_photos_anon_guard on storage.objects as restrictive
  for all to anon using (bucket_id<>'staff-photos')
  with check (bucket_id<>'staff-photos');
create policy staff_photos_authenticated_guard on storage.objects as restrictive
  for all to authenticated using (bucket_id<>'staff-photos' or (
    clearance_private.actor_role() is not null and
    ((storage.foldername(name))[1]=auth.uid()::text
      or clearance_private.actor_role() in ('admin','registrar'))))
  with check (bucket_id<>'staff-photos' or (
    clearance_private.actor_role() is not null and
    name ~ ('^'||auth.uid()::text||'/[0-9]+\.jpg$')));
create policy staff_photos_no_update on storage.objects as restrictive
  for update to authenticated using (bucket_id<>'staff-photos')
  with check (bucket_id<>'staff-photos');
create policy staff_photos_delete_guard on storage.objects as restrictive
  for delete to authenticated using (bucket_id<>'staff-photos' or (
    clearance_private.actor_role() is not null and
    ((storage.foldername(name))[1]=auth.uid()::text
      or clearance_private.actor_role()='admin')));

-- A pending, resubmitted step is no longer a decision. Keep the earlier name in
-- the append-only audit, not in the current step's approver fields.
create function clearance_private.clear_pending_approver() returns trigger
language plpgsql set search_path='' as $$
begin
  if new.acted_by is null then
    new.approver_name:=null; new.approver_position:=null;
    new.acted_for_profile_id:=null; new.acted_for_name:=null;
    new.acted_for_position:=null;
  end if;
  return new;
end;
$$;
create trigger clear_pending_approver before update on public.clearance_approvals
  for each row execute function clearance_private.clear_pending_approver();
revoke all on function clearance_private.clear_pending_approver()
  from public,anon,authenticated,service_role;

-- The UI asks the server whether this particular action needs a PIN. It never
-- reads Admin settings directly. The action RPC still rechecks the policy,
-- session, request and current authority immediately before changing anything.
create function public.approval_pin_required(p_request_id uuid,p_action text)
returns boolean language plpgsql security definer set search_path='' as $$
declare grace integer; session text;
begin
  if clearance_private.actor_role() is null or p_action is null
    or p_action not in ('verify','approve','confirm','release') then
    raise exception 'Action unavailable.';
  end if;
  perform clearance_private.approval_authority(auth.uid(),p_request_id,p_action);
  if exists(select 1 from public.app_settings where key='approval_pin_required' and value='false') then
    return false;
  end if;
  select (value::text)::integer into grace from public.app_settings where key='approval_pin_grace_minutes';
  session:=auth.jwt()->>'session_id';
  return not (coalesce(grace,0)>0 and coalesce(session,'')<>'' and exists(
    select 1 from public.approval_pins where profile_id=auth.uid()
      and request_id=p_request_id and action=p_action and session_id=session
      and used_at>clock_timestamp()-make_interval(mins=>grace)));
end;
$$;
revoke all on function public.approval_pin_required(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.approval_pin_required(uuid,text) to authenticated;

-- Keep legacy birthdates in the database, but do not send unused identity data
-- to a browser. Preserve the Registrar's role, stage and expected-step checks.
create or replace function public.get_registrar_review_request(
  p_request_id uuid,p_expected_status text,p_expected_step integer default null
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
  if clearance_private.actor_role() is distinct from 'registrar' then
    raise exception 'An active Registrar account with a changed password is required.';
  end if;
  select jsonb_build_object(
    'id',r.id,'reference_code',r.reference_code,'student_id',r.student_id,
    'student_name',r.student_name,'email',r.email,'student_type_code',r.student_type_code,
    'undergraduate_category',r.undergraduate_category,'submitted_at',r.submitted_at,
    'programs',jsonb_build_object('name',p.name),'academic_terms',jsonb_build_object('name',t.name)
  ) || clearance_private.request_choices(r.id) into result
  from public.clearance_requests r join public.programs p on p.id=r.program_id
  join public.academic_terms t on t.id=r.academic_term_id
  where r.id=p_request_id and r.status=p_expected_status
    and r.status in ('submitted','in_progress','awaiting_final_confirmation')
    and (r.status<>'in_progress' or r.current_step_order=p_expected_step);
  return result;
end;
$$;

-- Old OTP rows retain email addresses indefinitely otherwise. Retain one day:
-- comfortably beyond the longest send budget/token lifetime (one hour).
select cron.schedule('student-verification-retention','23 * * * *',
  $job$delete from public.student_email_verifications
    where created_at<clock_timestamp()-interval '1 day'$job$);
select cron.schedule('approval-pin-retention','29 * * * *',
  $job$delete from public.approval_pins
    where created_at<clock_timestamp()-interval '2 days'$job$);

notify pgrst,'reload schema';
commit;
