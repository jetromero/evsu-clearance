-- Apply once after 031. Voiding retains records, files and immutable history.
begin;
alter table public.clearance_requests
  add column voided_at timestamptz,
  add column voided_by uuid references public.profiles(id),
  add column void_reason text;
alter table public.clearance_requests drop constraint clearance_requests_status_check;
alter table public.clearance_requests add constraint clearance_requests_status_check
  check(status in ('submitted','in_progress','awaiting_final_confirmation','rejected','completed','voided'));
-- Keep completion/rejection facts when an issued or rejected request is voided.
alter table public.clearance_requests drop constraint clearance_requests_check1;
alter table public.clearance_requests add constraint request_rejection_state
  check(status='voided' or ((status='rejected')=(rejection_stage is not null)));
alter table public.clearance_requests drop constraint clearance_requests_check3;
alter table public.clearance_requests add constraint request_completion_state
  check((status='completed' and completed_at is not null)
    or (status='voided') or (status<>'completed' and completed_at is null));
alter table public.clearance_requests add constraint request_void_state check(
  (status='voided' and voided_at is not null and voided_by is not null
    and void_reason is not null and void_reason ~ '[^[:space:]]'
    and length(btrim(void_reason)) between 1 and 2000)
  or (status<>'voided' and voided_at is null and voided_by is null and void_reason is null));
grant select(voided_at,voided_by,void_reason) on public.clearance_requests to authenticated;
drop index public.one_active_request_per_student_term;
create unique index one_active_request_per_student_term
  on public.clearance_requests(student_id,academic_term_id)
  where status not in ('completed','voided');

alter table public.audit_log drop constraint audit_log_action_check;
alter table public.audit_log add constraint audit_log_action_check check(action in (
  'submitted','verified','approved','rejected','confirmed','resubmitted','released','voided',
  'deficiency_added','deficiency_resolved','comment_added','completed_comment_added',
  'attachment_uploaded','attachment_removed','attachment_expired','attachment_abandoned','attachment_viewed'));

create function public.void_clearance_request(p_request_id uuid,p_reason text,
  p_expected_status text,p_expected_updated_at timestamptz) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor public.profiles%rowtype; req public.clearance_requests%rowtype; stamp timestamptz;
begin
  select * into actor from public.profiles where id=auth.uid() and is_active
    and not must_change_password and role in ('admin','registrar') for share;
  if not found or clearance_private.is_password_recovery_session() then
    raise exception 'Admin or Registrar access required.';
  end if;
  if p_reason is null or p_reason !~ '[^[:space:]]'
    or length(btrim(p_reason)) not between 1 and 2000 then
    raise exception 'A void reason is required (1-2000 characters).';
  end if;
  select * into req from public.clearance_requests where id=p_request_id for update;
  if not found or req.status='voided' or req.status is distinct from p_expected_status
    or p_expected_updated_at is null or req.updated_at is distinct from p_expected_updated_at then
    raise exception 'This request has changed. Refresh before voiding it.';
  end if;
  stamp:=clock_timestamp();
  update public.clearance_requests set status='voided',voided_at=stamp,voided_by=actor.id,
    void_reason=btrim(p_reason),updated_at=stamp where id=req.id;
  -- Invalidate outstanding codes as well as rejecting all subsequent decisions.
  update public.approval_pins set expires_at=least(expires_at,stamp)
    where request_id=req.id and used_at is null;
  insert into public.audit_log(request_id,actor_id,actor_role,action,remarks,occurred_at)
    values(req.id,actor.id,actor.role,'voided',btrim(p_reason),stamp);
  return jsonb_build_object('request_id',req.id,'status','voided','voided_at',stamp);
end;
$$;
revoke all on function public.void_clearance_request(uuid,text,text,timestamptz)
  from public,anon,authenticated,service_role;
grant execute on function public.void_clearance_request(uuid,text,text,timestamptz) to authenticated;

create function clearance_private.voided_records_read_only() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  perform 1 from public.clearance_requests where id=new.request_id for update;
  if exists(select 1 from public.clearance_requests where id=new.request_id and status='voided') then
    raise exception 'Voided requests are read-only.';
  end if;
  return new;
end;
$$;
create trigger voided_comments_read_only before insert or update on public.request_comments
  for each row execute function clearance_private.voided_records_read_only();
create trigger voided_holds_read_only before insert or update on public.request_holds
  for each row execute function clearance_private.voided_records_read_only();
revoke all on function clearance_private.voided_records_read_only()
  from public,anon,authenticated,service_role;

-- Add void metadata to existing role-checked detail/reference RPCs. All earlier
-- authorization and rate limits execute before this wrapper reads any record.
alter function public.get_executive_request_detail(uuid) set schema clearance_private;
alter function clearance_private.get_executive_request_detail(uuid) rename to detail_before_void;
revoke all on function clearance_private.detail_before_void(uuid) from public,anon,authenticated,service_role;
create function public.get_executive_request_detail(p_request_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
  result:=clearance_private.detail_before_void(p_request_id);
  if result is null then return null; end if;
  return (result-'birthdate') || (select jsonb_build_object('voided_at',voided_at,'void_reason',void_reason,
    'updated_at',updated_at) from public.clearance_requests where id=p_request_id);
end;
$$;
revoke all on function public.get_executive_request_detail(uuid) from public,anon,authenticated,service_role;
grant execute on function public.get_executive_request_detail(uuid) to authenticated;

alter function public.student_lookup_reference(text,text,text) set schema clearance_private;
alter function clearance_private.student_lookup_reference(text,text,text) rename to lookup_before_void;
revoke all on function clearance_private.lookup_before_void(text,text,text) from public,anon,authenticated,service_role;
create function public.student_lookup_reference(p_reference text,p_ip_hash text,p_device_hash text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb; rows jsonb;
begin
  result:=clearance_private.lookup_before_void(p_reference,p_ip_hash,p_device_hash);
  select coalesce(jsonb_agg(r || jsonb_build_object('voided_at',req.voided_at,
    'void_reason',req.void_reason)),'[]'::jsonb) into rows
    from jsonb_array_elements(result->'requests') r
    join public.clearance_requests req on req.id=(r->>'request_id')::uuid;
  return result || jsonb_build_object('requests',rows);
end;
$$;
revoke all on function public.student_lookup_reference(text,text,text) from public,anon,authenticated,service_role;
grant execute on function public.student_lookup_reference(text,text,text) to service_role;

-- A historical release never masks a later void when the QR is checked.
create or replace function public.verify_qr(p_reference text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare req public.clearance_requests%rowtype; released public.releases%rowtype;
  approvers jsonb; valid boolean;
begin
  if coalesce(clearance_private.actor_role(),'') not in ('registrar','admin') then
    raise exception 'Action unavailable.';
  end if;
  if p_reference is null or upper(btrim(p_reference)) !~ '^EVSU-([23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{4}-){2}[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{4}$'
    then return jsonb_build_object('valid',false,'released',false,'can_release',false); end if;
  select * into req from public.clearance_requests where upper(reference_code)=upper(btrim(p_reference)) for share;
  if not found then return jsonb_build_object('valid',false,'released',false,'can_release',false); end if;
  select * into released from public.releases where request_id=req.id;
  valid:=req.status='completed' and req.completed_at is not null and clearance_private.all_steps_approved(req.id);
  select coalesce(jsonb_agg(jsonb_build_object('step_order',step_order,'position_name',position_name,
    'approver_name',approver_name,'approver_position',approver_position,'acted_at',acted_at,
    'acted_for_name',acted_for_name,'acted_for_position',acted_for_position) order by step_order),'[]'::jsonb)
    into approvers from public.clearance_approvals where request_id=req.id and status='approved';
  return jsonb_build_object('valid',valid,'request_id',req.id,'reference_code',req.reference_code,
    'student_name',req.student_name,'status',case when req.status='voided' then 'voided'
      when released.request_id is not null then 'released' else req.status end,
    'completed_at',req.completed_at,'approvers',approvers,'released',released.request_id is not null,
    'released_at',released.released_at,'can_release',valid and released.request_id is null,
    'qr_content',case when valid then req.reference_code else null end,
    'completed_comments',clearance_private.completed_comment_list(req.id));
end;
$$;

-- Analytics uses invoker views, retaining executive-only RLS and stable columns.
create or replace view public.analytics_terms with(security_invoker=true,security_barrier=true) as
select t.id as academic_term_id,t.name as term_name,t.starts_on,
  count(r.id) filter(where r.undergraduate_category='shiftee') as shiftees,
  count(r.id) filter(where r.undergraduate_category='transferee') as transferees
from public.academic_terms t left join public.clearance_requests r on r.academic_term_id=t.id
  and r.undergraduate_category in ('shiftee','transferee') and r.status<>'voided'
where (select clearance_private.actor_role()) in ('admin','registrar') group by t.id,t.name,t.starts_on;
create or replace view public.analytics_program_counts with(security_invoker=true,security_barrier=true) as
select r.academic_term_id,p.id as program_id,p.code as program_code,p.name as program_name,
  count(*) filter(where r.undergraduate_category='shiftee') as shiftees,
  count(*) filter(where r.undergraduate_category='transferee') as transferees
from public.clearance_requests r join public.programs p on p.id=r.program_id
where r.undergraduate_category in ('shiftee','transferee') and r.status<>'voided'
  and (select clearance_private.actor_role()) in ('admin','registrar')
group by r.academic_term_id,p.id,p.code,p.name;
create or replace view public.analytics_reasons with(security_invoker=true,security_barrier=true) as
select r.academic_term_id,reason.id as reason_id,reason.label as reason_label,count(*) as request_count
from public.clearance_requests r join public.exit_survey_responses s on s.request_id=r.id
join public.reasons reason on reason.id=s.reason_id
where r.undergraduate_category in ('shiftee','transferee') and r.status<>'voided'
  and (select clearance_private.actor_role()) in ('admin','registrar')
group by r.academic_term_id,reason.id,reason.label;
create or replace view public.analytics_destinations with(security_invoker=true,security_barrier=true) as
select r.academic_term_id,source.id as source_program_id,source.code as source_code,source.name as source_name,
  destination.id as destination_program_id,destination.code as destination_code,
  destination.name as destination_name,d.name as destination_department,count(*) as request_count
from public.clearance_requests r join public.exit_survey_responses s on s.request_id=r.id
join public.programs source on source.id=r.program_id
join public.programs destination on destination.id=s.destination_program_id
join public.departments d on d.id=destination.department_id
where r.undergraduate_category='shiftee' and r.status<>'voided'
  and (select clearance_private.actor_role()) in ('admin','registrar')
group by r.academic_term_id,source.id,source.code,source.name,destination.id,destination.code,destination.name,d.name;

notify pgrst,'reload schema';
commit;
