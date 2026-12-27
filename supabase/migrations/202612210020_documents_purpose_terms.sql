-- Backend contract only; existing requests retain their original consent records.
begin;

create table public.document_types (
 id uuid primary key default gen_random_uuid(),
 label text not null check (length(btrim(label)) between 1 and 200),
 sort_order integer not null default 0,
 is_active boolean not null default true
);
create table public.clearance_purposes (
 id uuid primary key default gen_random_uuid(),
 label text not null check (length(btrim(label)) between 1 and 200),
 sort_order integer not null default 0,
 is_active boolean not null default true,
 requires_other_text boolean not null default false
);
alter table public.document_types enable row level security;
alter table public.clearance_purposes enable row level security;
revoke all on public.document_types, public.clearance_purposes from public, anon, authenticated;
grant select on public.document_types, public.clearance_purposes to anon, authenticated;
grant insert, update, delete on public.document_types, public.clearance_purposes to authenticated;
create policy active_documents on public.document_types for select to anon, authenticated using (is_active);
create policy admin_documents on public.document_types for all to authenticated
 using (clearance_private.actor_role() = 'admin') with check (clearance_private.actor_role() = 'admin');
create policy active_purposes on public.clearance_purposes for select to anon, authenticated using (is_active);
create policy admin_purposes on public.clearance_purposes for all to authenticated
 using (clearance_private.actor_role() = 'admin') with check (clearance_private.actor_role() = 'admin');
-- Placeholder options: replace labels before opening the form to students.
insert into public.document_types(label,sort_order) values
 ('Transcript of Records (placeholder)',1),('Certificate of Grades (placeholder)',2);
insert into public.clearance_purposes(label,sort_order,requires_other_text) values
 ('Employment (placeholder)',1,false),('Further studies (placeholder)',2,false),('Other',3,true);

alter table public.clearance_requests
 add column purpose_id uuid references public.clearance_purposes(id),
 add column purpose_other_text text check (length(purpose_other_text) between 1 and 2000),
 add column purpose_label text,
 add column terms_version text;
-- Snapshots keep historical labels readable after an option is renamed/deactivated.
create table public.request_documents (
 request_id uuid not null references public.clearance_requests(id),
 document_type_id uuid not null references public.document_types(id),
 label text not null,
 primary key (request_id,document_type_id)
);
create index request_documents_type on public.request_documents(document_type_id);
alter table public.request_documents enable row level security;
revoke all on public.request_documents from public, anon, authenticated;
grant select on public.request_documents to authenticated;
create policy staff_request_documents on public.request_documents for select to authenticated
 using (clearance_private.can_read_request(request_id));
grant select(purpose_id,purpose_other_text,purpose_label,terms_version) on public.clearance_requests to authenticated;

-- A published version is immutable. Publish a NEW key, then switch the pointer.
-- One version covers both texts; reuse privacy_notice_version and consented_at.
insert into public.app_settings(key,value) values
 ('consent_texts:v1',jsonb_build_object(
   'terms','Placeholder for school review. The clearance and its QR code are non-transferable and cannot be given to anyone else.',
   'privacy','Placeholder for school review. We process student identity, contact details, clearance records and academic standing information to manage clearance requests.')),
 ('current_consent_version','"v1"');
grant select on public.app_settings to anon;
create policy public_consent_texts on public.app_settings for select to anon, authenticated
 using (key = 'current_consent_version' or key like 'consent_texts:%');

create function clearance_private.protect_consent_texts() returns trigger
language plpgsql set search_path='' as $$
begin
 if TG_OP = 'UPDATE' and (old.key like 'consent_texts:%' or old.key = 'current_consent_version') and new.key <> old.key then
   raise exception 'Consent setting keys cannot be renamed.';
 end if;
 if new.key like 'consent_texts:%' then
   if TG_OP = 'UPDATE' and new.value is distinct from old.value then
     raise exception 'Publish a new consent version instead of changing published text.';
   end if;
   if length(substr(new.key,15)) not between 1 and 50
     or jsonb_typeof(new.value) is distinct from 'object'
     or jsonb_typeof(new.value->'terms') is distinct from 'string'
     or jsonb_typeof(new.value->'privacy') is distinct from 'string'
     or length(btrim(new.value->>'terms')) = 0 or length(btrim(new.value->>'privacy')) = 0 then
     raise exception 'Both terms and privacy text are required.';
   end if;
 elsif new.key = 'current_consent_version' then
   if jsonb_typeof(new.value) is distinct from 'string' or not exists (
     select 1 from public.app_settings where key = 'consent_texts:' || (new.value #>> '{}')
   ) then raise exception 'Publish the consent texts before selecting their version.'; end if;
 end if;
 new.updated_at := now();
 return new;
end;
$$;
create trigger protect_consent_texts before insert or update on public.app_settings
 for each row execute function clearance_private.protect_consent_texts();

create function clearance_private.save_request_choices(p_request_id uuid,p_details jsonb) returns void
language plpgsql security definer set search_path='' as $$
declare version text; purpose public.clearance_purposes%rowtype; ids uuid[]; other_text text;
begin
 -- Keep publication and option edits from racing validation within this transaction.
 select value #>> '{}' into version from public.app_settings where key='current_consent_version' for share;
 if p_details->'privacy_consent' is distinct from 'true'::jsonb then
   raise exception 'Terms and privacy consent is required.';
 end if;
 if p_details->>'terms_version' is distinct from version
   or p_details->>'privacy_notice_version' is distinct from version or version is null then
   raise exception 'Read and accept the current terms and privacy notice.';
 end if;
 if jsonb_typeof(p_details->'document_type_ids') is distinct from 'array' then
   raise exception 'Choose at least one active document type.';
 end if;
 select array_agg(distinct value::uuid) into ids from jsonb_array_elements_text(p_details->'document_type_ids');
 if coalesce(cardinality(ids),0)=0 or array_position(ids,null) is not null then
   raise exception 'Choose at least one active document type.';
 end if;
 perform 1 from public.document_types where id=any(ids) and is_active order by id for share;
 if (select count(*) from public.document_types where id=any(ids) and is_active) <> cardinality(ids) then
   raise exception 'Choose at least one active document type.';
 end if;
 select * into purpose from public.clearance_purposes where id=(p_details->>'purpose_id')::uuid and is_active for share;
 if not found then raise exception 'Choose an active clearance purpose.'; end if;
 other_text := nullif(btrim(p_details->>'purpose_other_text'),'');
 if purpose.requires_other_text and (other_text is null or length(other_text)>2000) then
   raise exception 'Enter the other purpose (up to 2000 characters).';
 end if;
 update public.clearance_requests set purpose_id=purpose.id,purpose_label=purpose.label,
   purpose_other_text=case when purpose.requires_other_text then other_text end,
   terms_version=version,privacy_notice_version=version,privacy_consent=true,consented_at=now()
 where id=p_request_id;
 delete from public.request_documents where request_id=p_request_id;
 insert into public.request_documents(request_id,document_type_id,label)
 select p_request_id,id,label from public.document_types where id=any(ids);
end;
$$;

-- Internal serializer: called only after the caller's existing access checks.
create function clearance_private.request_choices(p_request_id uuid) returns jsonb
language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
   'purpose_id',r.purpose_id,'purpose_label',r.purpose_label,'purpose_other_text',r.purpose_other_text,
   'terms_version',r.terms_version,'privacy_notice_version',r.privacy_notice_version,
   'privacy_consent',r.privacy_consent,'consented_at',r.consented_at,
   'documents',(select coalesce(jsonb_agg(jsonb_build_object('document_type_id',d.document_type_id,'label',d.label)
     order by d.label,d.document_type_id),'[]'::jsonb) from public.request_documents d where d.request_id=r.id))
 from public.clearance_requests r where r.id=p_request_id;
$$;
create or replace function public.submit_clearance_request(p_verification_token_hash text,p_details jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare email text; result jsonb;
begin
 email:=clearance_private.validate_student_email(clearance_private.consume_student_token(p_verification_token_hash,'submit'));
 result:=clearance_private.create_verified_request(
 p_details->>'student_id',p_details->>'student_name',email,
 (p_details->>'program_id')::uuid,(p_details->>'academic_term_id')::uuid,p_details->>'student_type_code',
 (p_details->>'privacy_consent')::boolean,p_details->>'privacy_notice_version',p_details->>'undergraduate_category',
 null,(p_details->>'reason_id')::uuid,p_details->>'other_reason',(p_details->>'destination_program_id')::uuid);
 if result->>'request_id' is not null then
   perform clearance_private.save_request_choices((result->>'request_id')::uuid,p_details);
 end if;
 return result;
end;
$$;

create or replace function public.resubmit_clearance_request(p_verification_token_hash text,p_request_id uuid,p_details jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare email text; result jsonb;
begin
 email:=clearance_private.validate_student_email(clearance_private.consume_student_token(p_verification_token_hash,'submit'));
 result:=clearance_private.resubmit_verified_request(p_request_id,p_details->>'student_name',email,
 (p_details->>'privacy_consent')::boolean,p_details->>'privacy_notice_version',null,
 (p_details->>'reason_id')::uuid,p_details->>'other_reason',(p_details->>'destination_program_id')::uuid);
 if result->>'accepted' is distinct from 'true' then raise exception 'Request unavailable.'; end if;
 perform clearance_private.save_request_choices(p_request_id,p_details);
 return result;
end;
$$;

create or replace function public.student_lookup_reference(p_reference text,p_ip_hash text,p_device_hash text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb; stamp timestamptz;
begin
 perform pg_advisory_xact_lock(hashtextextended('lookup/ip/'||p_ip_hash,0));
 perform pg_advisory_xact_lock(hashtextextended('lookup/device/'||p_device_hash,0));
 stamp:=clock_timestamp();
 if (select count(*) from clearance_private.student_access_events where kind='lookup' and ip_hash=p_ip_hash and created_at>stamp-interval '15 minutes')>=5
 or (select count(*) from clearance_private.student_access_events where kind='lookup' and device_hash=p_device_hash and created_at>stamp-interval '15 minutes')>=5 then
   return jsonb_build_object('requests','[]'::jsonb);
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
      'actor_role', l.actor_role, 'action', l.action, 'step_order', l.step_order,
      'remarks', l.remarks, 'occurred_at', l.occurred_at
    ) order by l.occurred_at, l.id), '[]'::jsonb) from public.audit_log l where l.request_id = r.id
      and l.action in ('submitted','verified','approved','rejected','confirmed','resubmitted')),
    'open_deficiencies', (select coalesce(jsonb_agg(jsonb_build_object(
      'id', d.id, 'type', d.type, 'type_name', dt.name, 'subject_code', d.subject_code,
      'subject_title', d.subject_title, 'term_received', d.term_received, 'deadline', d.deadline,
      'description', d.description, 'remarks', d.remarks, 'created_at', d.created_at
    ) order by d.created_at, d.id), '[]'::jsonb)
      from public.request_deficiencies d join public.deficiency_types dt on dt.code = d.type
      where d.request_id = r.id and d.resolved_at is null)
  ) || clearance_private.request_choices(r.id) order by r.submitted_at desc), '[]'::jsonb) into result
  from public.clearance_requests r
  join public.programs p on p.id = r.program_id
  join public.academic_terms t on t.id = r.academic_term_id
  where upper(r.reference_code) = upper(btrim(p_reference));

 if jsonb_array_length(result)=0 then
   insert into clearance_private.student_access_events(kind,ip_hash,device_hash) values('lookup',p_ip_hash,p_device_hash);
 end if;
 return jsonb_build_object('requests',result);
end;
$$;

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
  ) || clearance_private.request_choices(r.id) into result
  from public.clearance_requests r
  join public.programs p on p.id = r.program_id
  join public.academic_terms t on t.id = r.academic_term_id
  where r.id = p_request_id and r.status = p_expected_status
    and r.status in ('submitted', 'in_progress', 'awaiting_final_confirmation')
    and (r.status <> 'in_progress' or r.current_step_order = p_expected_step);
  return result;
end;
$$;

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
  ) || clearance_private.request_choices(r.id) into result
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

create or replace function public.list_registrar_final_requests(p_page integer default 0)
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
    ) || clearance_private.request_choices(r.id) as request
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
create or replace function public.get_signatory_history(
  p_page integer default 0,
  p_search text default null,
  p_action text default null
)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  actor uuid := (select auth.uid());
  search_text text := lower(btrim(coalesce(p_search, '')));
  today_start timestamptz := date_trunc('day', now() at time zone 'Asia/Manila')
    at time zone 'Asia/Manila';
  today_end timestamptz := (date_trunc('day', now() at time zone 'Asia/Manila')
    + interval '1 day') at time zone 'Asia/Manila';
  result jsonb;
begin
  if clearance_private.actor_role() is distinct from 'staff' then
    raise exception 'An active signatory account with a changed password is required.';
  end if;
  if p_page is null or p_page < 0 or p_page > 100000 then
    raise exception 'Choose a valid history page.';
  end if;
  if length(search_text) > 200 then
    raise exception 'Use up to 200 characters to search history.';
  end if;
  if p_action is not null and p_action not in ('approved', 'rejected') then
    raise exception 'Choose an approval or rejection filter.';
  end if;

  -- No actor ID is accepted from the caller. Decisions remain visible to their
  -- original author after reassignment, resubmission, or completion.
  with own_decisions as (
    select l.id, l.request_id, l.action, l.step_order, l.remarks, l.occurred_at,
      r.reference_code, r.student_name, r.student_id, r.student_type_code,
      r.undergraduate_category, pr.name as program, t.name as term,
      a.position_name
    from public.audit_log l
    join public.clearance_requests r on r.id = l.request_id
    join public.programs pr on pr.id = r.program_id
    join public.academic_terms t on t.id = r.academic_term_id
    left join public.clearance_approvals a
      on a.request_id = l.request_id and a.step_order = l.step_order
    where l.actor_id = actor and l.actor_role = 'staff'
      and l.action in ('approved', 'rejected') and l.step_order is not null
  ), filtered as (
    select * from own_decisions d
    where (p_action is null or d.action = p_action)
      and (search_text = '' or strpos(lower(concat_ws(' ', d.student_name,
        d.student_id, d.reference_code, d.program, d.position_name)), search_text) > 0)
  ), page as (
    select * from filtered order by occurred_at desc, id desc
    limit 25 offset (p_page::bigint * 25)
  )
  select jsonb_build_object(
    'items', coalesce((select jsonb_agg(to_jsonb(p) || clearance_private.request_choices(p.request_id) order by p.occurred_at desc, p.id desc)
      from page p), '[]'::jsonb),
    'total_count', (select count(*) from filtered),
    'done_today', (select count(*) from own_decisions
      where occurred_at >= today_start and occurred_at < today_end),
    'as_of', now()
  ) into result;
  return result;
end;
$$;


revoke all on function clearance_private.protect_consent_texts(),
 clearance_private.save_request_choices(uuid,jsonb),clearance_private.request_choices(uuid)
 from public,anon,authenticated,service_role;
-- Replaced public functions retain their existing restricted EXECUTE grants.
notify pgrst,'reload schema';
commit;
