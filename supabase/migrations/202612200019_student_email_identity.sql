-- Apply once after 018. Old references and birthdates are retained.
begin;
create table public.app_settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now(),
  check (key <> 'student_email_policy' or value in ('"any_verified"'::jsonb, '"evsu_only"'::jsonb)),
  check (key <> 'allowed_student_email_domains' or jsonb_typeof(value) = 'array')
);
alter table public.app_settings enable row level security;
revoke all on public.app_settings from public, anon, authenticated;
grant select, insert, update on public.app_settings to authenticated;
create policy admin_settings on public.app_settings for all to authenticated
using (exists(select 1 from public.profiles where id = auth.uid() and role = 'admin' and is_active and not must_change_password))
with check (exists(select 1 from public.profiles where id = auth.uid() and role = 'admin' and is_active and not must_change_password));
insert into public.app_settings(key,value) values
 ('student_email_policy','"any_verified"'), ('allowed_student_email_domains','["evsu.edu.ph"]'),
 ('blocked_student_email_domains','["mailinator.com","guerrillamail.com","guerrillamail.net","guerrillamail.org","guerrillamail.de","sharklasers.com","grr.la","guerrillamailblock.com","pokemail.net","spam4.me","tempmail.com","temp-mail.org","10minutemail.com","10minutemail.net","yopmail.com","yopmail.fr","yopmail.net","getnada.com","maildrop.cc","dispostable.com","trashmail.com","throwawaymail.com"]');

create table public.student_email_verifications (
 id uuid primary key,
 email text not null,
 purpose text not null check (purpose in ('submit','recover')),
 code_hash text not null check (code_hash ~ '^[0-9a-f]{64}$'),
 expires_at timestamptz not null,
 attempts integer not null default 0 check (attempts between 0 and 5),
 verified_at timestamptz,
 token_hash text unique check (token_hash ~ '^[0-9a-f]{64}$'),
 token_expires_at timestamptz,
 consumed_at timestamptz,
 created_at timestamptz not null default now(),
 ip_hash text not null check (ip_hash ~ '^[0-9a-f]{64}$')
);
create index student_otp_email_time on public.student_email_verifications(email,created_at);
create index student_otp_ip_time on public.student_email_verifications(ip_hash,created_at);
alter table public.student_email_verifications enable row level security;
revoke all on public.student_email_verifications from public, anon, authenticated;
-- No client policies: even signed-in staff/Admin cannot read codes or tokens.
create table clearance_private.student_access_events (
 id bigint generated always as identity primary key,
 kind text not null,
 ip_hash text not null,
 device_hash text,
 created_at timestamptz not null default clock_timestamp()
);
create index student_access_ip on clearance_private.student_access_events(kind,ip_hash,created_at);
create index student_access_device on clearance_private.student_access_events(kind,device_hash,created_at);
alter table clearance_private.student_access_events enable row level security;
revoke all on clearance_private.student_access_events from public, anon, authenticated;

create function clearance_private.validate_student_email(p_email text) returns text
language plpgsql security definer set search_path = '' as $$
declare email text := lower(btrim(p_email)); domain text; policy text; domains jsonb;
begin
 if email is null or length(email) > 254 or email !~ '^[^[:space:]<>@,;]+@[^[:space:]<>@,;]+\.[^[:space:]<>@,;]+$' then
   raise exception 'Enter a valid email address.';
 end if;
 domain := split_part(email,'@',2);
 select value into domains from public.app_settings where key='blocked_student_email_domains';
 if exists(select 1 from jsonb_array_elements_text(coalesce(domains,'[]')) d where domain=lower(btrim(d)) or right(domain,length(btrim(d))+1)='.'||lower(btrim(d))) then
   raise exception 'Temporary email addresses are not accepted. Use your regular email address.';
 end if;
 select value #>> '{}' into policy from public.app_settings where key='student_email_policy';
 if coalesce(policy,'any_verified') = 'evsu_only' then
   select value into domains from public.app_settings where key='allowed_student_email_domains';
   if not exists(select 1 from jsonb_array_elements_text(coalesce(domains,'["evsu.edu.ph"]')) d where domain=lower(btrim(d))) then
     raise exception 'Use an email address from an allowed EVSU domain. Contact the Registrar if you need help.';
   end if;
 end if;
 return email;
end;
$$;

create function public.student_reserve_otp(p_id uuid,p_email text,p_purpose text,p_code_hash text,p_ip_hash text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_email text := clearance_private.validate_student_email(p_email); stamp timestamptz;
begin
 -- Serialize both limits across parallel Edge Function instances.
 perform pg_advisory_xact_lock(hashtextextended('otp/ip/'||p_ip_hash,0));
 perform pg_advisory_xact_lock(hashtextextended('otp/email/'||v_email,0));
 stamp := clock_timestamp();
 if exists(select 1 from public.student_email_verifications v where v.email=v_email and created_at>stamp-interval '60 seconds') then
   return jsonb_build_object('error','Wait 60 seconds before requesting another code.');
 end if;
 if (select count(*) from public.student_email_verifications v where v.email=v_email and created_at>stamp-interval '1 hour') >= 3
 or (select count(*) from public.student_email_verifications where ip_hash=p_ip_hash and created_at>stamp-interval '1 hour') >= 10 then
   return jsonb_build_object('error','Too many code requests. Try again in one hour.');
 end if;
 update public.student_email_verifications v set expires_at=stamp
 where v.email=v_email and purpose=p_purpose and verified_at is null;
 insert into public.student_email_verifications(id,email,purpose,code_hash,expires_at,ip_hash,created_at)
 values(p_id,v_email,p_purpose,p_code_hash,stamp+interval '10 minutes',p_ip_hash,stamp);
 return jsonb_build_object('accepted',true,'email',v_email);
end;
$$;

create function public.student_verify_otp(p_id uuid,p_email text,p_purpose text,p_code_hash text,p_token_hash text,p_ip_hash text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v public.student_email_verifications%rowtype; stamp timestamptz;
begin
 perform pg_advisory_xact_lock(hashtextextended('verify/ip/'||p_ip_hash,0));
 stamp := clock_timestamp();
 if (select count(*) from clearance_private.student_access_events where kind='verify' and ip_hash=p_ip_hash and created_at>stamp-interval '1 hour')>=50 then
   return jsonb_build_object('accepted',false);
 end if;
 insert into clearance_private.student_access_events(kind,ip_hash) values('verify',p_ip_hash);
 select * into v from public.student_email_verifications where id=p_id for update;
 if not found or v.email<>lower(btrim(p_email)) or v.purpose<>p_purpose or v.verified_at is not null
 or v.expires_at<=clock_timestamp() or v.attempts>=5 then return jsonb_build_object('accepted',false); end if;
 -- Return failures normally so the failed-attempt increment COMMITs.
 update public.student_email_verifications set attempts=attempts+1 where id=v.id;
 if v.code_hash<>p_code_hash then return jsonb_build_object('accepted',false); end if;
 update public.student_email_verifications set verified_at=clock_timestamp(),token_hash=p_token_hash,
 token_expires_at=clock_timestamp()+interval '30 minutes' where id=v.id;
 return jsonb_build_object('accepted',true);
end;
$$;

create function clearance_private.consume_student_token(p_hash text,p_purpose text) returns text
language plpgsql security definer set search_path='' as $$
declare email text;
begin
 update public.student_email_verifications set consumed_at=clock_timestamp()
 where token_hash=p_hash and purpose=p_purpose and verified_at is not null
 and consumed_at is null and token_expires_at>clock_timestamp() returning student_email_verifications.email into email;
 if not found then raise exception 'Verify your email again before continuing.'; end if;
 return email;
end;
$$;

alter table public.clearance_requests alter column birthdate drop not null;
create unique index request_reference_case_insensitive on public.clearance_requests(upper(reference_code));
create or replace function clearance_private.generate_reference_code() returns text
language plpgsql volatile set search_path='' as $$
declare alphabet constant text := '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
 bits bigint := ('x'||substr(replace(gen_random_uuid()::text,'-',''),1,12)||substr(replace(gen_random_uuid()::text,'-',''),1,3))::bit(60)::bigint;
 code text := 'EVSU';
begin
 for i in 1..12 loop
   if (i-1)%4=0 then code:=code||'-'; end if;
   code:=code||substr(alphabet,(bits & 31)::integer+1,1); bits:=bits>>5;
 end loop;
 return code;
end;
$$;

-- Delete the old bypasses, including the birthdate-authorized push registration.
drop function public.submit_clearance_request(text,text,date,text,uuid,uuid,text,boolean,text,text,text,uuid,text,uuid);
drop function public.resubmit_clearance_request(uuid,text,date,text,text,boolean,text,text,uuid,text,uuid);
drop function public.get_student_clearance_history(text,date);
drop function public.update_student_push_token(text,date,text);

create or replace function clearance_private.create_verified_request(
  p_student_id text,
  p_student_name text,
  p_email text,
  p_program_id uuid,
  p_academic_term_id uuid,
  p_student_type_code text,
  p_privacy_consent boolean,
  p_privacy_notice_version text,
  p_undergraduate_category text default null,
  p_device_push_token text default null,
  p_reason_id uuid default null,
  p_other_reason text default null,
  p_destination_program_id uuid default null
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  req public.clearance_requests%rowtype;
  kind public.student_types%rowtype;
  program_department uuid;
  step_count integer;
begin
  select * into kind from public.student_types where code = p_student_type_code and is_active;
  if not found then raise exception 'Choose an active student type.'; end if;
  if not kind.clearance_required then
    return jsonb_build_object('status', 'not_required', 'message', 'Clearance not required');
  end if;
  if p_privacy_consent is distinct from true then raise exception 'Privacy consent is required.'; end if;
  if p_student_type_code = 'undergraduate' then
    if p_undergraduate_category is null or p_undergraduate_category not in ('shiftee','transferee','returnee') then
      raise exception 'Choose shiftee, transferee, or returnee.';
    end if;
  elsif p_undergraduate_category is not null then
    raise exception 'Undergraduate category does not apply to this student type.';
  end if;
  select p.department_id into program_department
  from public.programs p join public.departments d on d.id = p.department_id
  where p.id = p_program_id and p.is_active and d.is_active;
  if not found then raise exception 'Choose an active program and department.'; end if;
  if not exists (select 1 from public.academic_terms where id = p_academic_term_id and accepts_requests) then
    raise exception 'This academic term is not accepting requests.';
  end if;

  -- The existing UNIQUE constraint arbitrates collisions, including concurrent
  -- submissions. Retry only reference collisions; a duplicate active student
  -- request still reaches the original generic error handler below.
  for attempt in 1..10 loop
    insert into public.clearance_requests(
      student_id, student_name, birthdate, email, program_id, department_id,
      academic_term_id, student_type_code, undergraduate_category,
      privacy_consent, privacy_notice_version, device_push_token, current_step_order
    ) values (
      upper(btrim(p_student_id)), btrim(p_student_name), null, lower(btrim(p_email)),
      p_program_id, program_department, p_academic_term_id, p_student_type_code,
      p_undergraduate_category, true, btrim(p_privacy_notice_version),
      nullif(btrim(p_device_push_token), ''), 1
    ) on conflict do nothing
    returning * into req;
    exit when found;
  end loop;
  if req.id is null then
    raise exception 'Could not allocate a reference code. Please try submitting again.';
  end if;

  -- One INSERT snapshots the entire flow. Later edits only affect new requests.
  insert into public.clearance_approvals(request_id, step_order, position_id, position_name, is_department_scoped)
  select req.id, s.step_order, p.id, p.name, p.is_department_scoped
  from public.clearance_steps s join public.positions p on p.id = s.position_id
  where s.student_type_code = p_student_type_code;
  get diagnostics step_count = row_count;
  if step_count = 0 then raise exception 'The clearance flow has not been configured.'; end if;
  if exists (
    select 1 from public.clearance_approvals a join public.positions p on p.id = a.position_id
    where a.request_id = req.id and not p.is_active
  ) then raise exception 'An office in this flow is inactive; contact the Registrar.'; end if;

  perform clearance_private.save_exit_survey(req.id, p_reason_id, p_other_reason, p_destination_program_id);
  insert into public.audit_log(request_id, actor_role, action) values (req.id, 'student', 'submitted');
  return jsonb_build_object('request_id', req.id, 'reference_code', req.reference_code, 'status', req.status);
exception when unique_violation then
  -- Never return an existing student's reference, name, or request through INSERT.
  raise exception 'Submission could not be accepted. Check your details or use Check Status.';
end;
$$;


create function clearance_private.resubmit_verified_request(
  p_request_id uuid,
  p_student_name text, p_email text, p_privacy_consent boolean, p_privacy_notice_version text,
  p_device_push_token text default null, p_reason_id uuid default null,
  p_other_reason text default null, p_destination_program_id uuid default null
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  req public.clearance_requests%rowtype;
  resumed_status text;
begin
  select * into req from public.clearance_requests
  where id = p_request_id and lower(btrim(email)) = p_email
  for update;
  if not found or req.status <> 'rejected' then
    return jsonb_build_object('accepted', false, 'message', 'Request unavailable.');
  end if;
  if p_privacy_consent is distinct from true then raise exception 'Privacy consent is required.'; end if;
  resumed_status := case req.rejection_stage
    when 'verification' then 'submitted'
    when 'signatory' then 'in_progress'
    when 'final_confirmation' then 'awaiting_final_confirmation' end;
  perform clearance_private.save_exit_survey(req.id, p_reason_id, p_other_reason, p_destination_program_id);
  if req.rejection_stage = 'signatory' then
    update public.clearance_approvals set status = 'pending', acted_by = null,
      acted_at = null, remarks = null
    where request_id = req.id and step_order = req.current_step_order;
  end if;
  update public.clearance_requests set student_name = btrim(p_student_name), email = lower(btrim(p_email)),
    device_push_token = nullif(btrim(p_device_push_token), ''), status = resumed_status,
    rejection_stage = null, rejection_remarks = null, resubmission_count = resubmission_count + 1,
    privacy_consent = true, privacy_notice_version = btrim(p_privacy_notice_version),
    consented_at = now(), updated_at = now()
  where id = req.id;
  insert into public.audit_log(request_id, actor_role, action, step_order)
  values (req.id, 'student', 'resubmitted', req.current_step_order);
  return jsonb_build_object('accepted', true, 'reference_code', req.reference_code, 'status', resumed_status);
end;
$$;



create function public.submit_clearance_request(p_verification_token_hash text,p_details jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare email text; result jsonb;
begin
 email:=clearance_private.validate_student_email(clearance_private.consume_student_token(p_verification_token_hash,'submit'));
 result:=clearance_private.create_verified_request(
 p_details->>'student_id',p_details->>'student_name',email,
 (p_details->>'program_id')::uuid,(p_details->>'academic_term_id')::uuid,p_details->>'student_type_code',
 (p_details->>'privacy_consent')::boolean,p_details->>'privacy_notice_version',p_details->>'undergraduate_category',
 null,(p_details->>'reason_id')::uuid,p_details->>'other_reason',(p_details->>'destination_program_id')::uuid);
 return result;
end;
$$;
create function public.resubmit_clearance_request(p_verification_token_hash text,p_request_id uuid,p_details jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare email text; result jsonb;
begin
 email:=clearance_private.validate_student_email(clearance_private.consume_student_token(p_verification_token_hash,'submit'));
 result:=clearance_private.resubmit_verified_request(p_request_id,p_details->>'student_name',email,
 (p_details->>'privacy_consent')::boolean,p_details->>'privacy_notice_version',null,
 (p_details->>'reason_id')::uuid,p_details->>'other_reason',(p_details->>'destination_program_id')::uuid);
 if result->>'accepted' is distinct from 'true' then raise exception 'Request unavailable.'; end if;
 return result;
end;
$$;

create function public.student_lookup_reference(p_reference text,p_ip_hash text,p_device_hash text)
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
  ) order by r.submitted_at desc), '[]'::jsonb) into result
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
create function public.student_recover_references(p_verification_token_hash text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_email text; refs jsonb;
begin
 v_email:=clearance_private.consume_student_token(p_verification_token_hash,'recover');
 select coalesce(jsonb_agg(reference_code order by submitted_at desc),'[]') into refs
 from public.clearance_requests r where lower(btrim(r.email))=v_email;
 return jsonb_build_object('email',v_email,'references',refs);
end;
$$;

-- Only our Edge Functions can execute these RPCs. There is no anonymous SQL path.
do $$ declare fn record; begin
 for fn in select oid::regprocedure as signature from pg_proc where pronamespace='public'::regnamespace
 and proname in ('student_reserve_otp','student_verify_otp','submit_clearance_request','resubmit_clearance_request','student_lookup_reference','student_recover_references') loop
   execute format('revoke all on function %s from public, anon, authenticated',fn.signature);
   execute format('grant execute on function %s to service_role',fn.signature);
 end loop;
 for fn in select oid::regprocedure as signature from pg_proc where pronamespace='clearance_private'::regnamespace
 and proname in ('validate_student_email','consume_student_token','create_verified_request','resubmit_verified_request') loop
   execute format('revoke all on function %s from public, anon, authenticated, service_role',fn.signature);
 end loop;
end $$;
notify pgrst,'reload schema';
commit;
