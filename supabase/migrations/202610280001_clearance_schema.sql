-- EVSU Ormoc Clearance: initial schema. Run ONCE in a fresh Supabase project.
-- Paste this WHOLE file into SQL Editor as the database owner and click Run.
-- Atomic migration: an error rolls everything back. No real students are seeded.
-- Auth users are created only by the Admin's trusted Edge Function (or manually
-- for the first Admin). Never create accounts from anonymous signup metadata.
begin;

create schema clearance_private;
revoke all on schema clearance_private from public, anon, authenticated;
grant usage on schema clearance_private to authenticated;

-- 1. Reference data ----------------------------------------------------------
create table public.departments (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code = upper(btrim(code)) and length(code) between 1 and 30),
  name text not null check (length(btrim(name)) between 1 and 150),
  is_active boolean not null default true
);

create table public.programs (
  id uuid primary key default gen_random_uuid(),
  department_id uuid not null references public.departments(id),
  code text not null unique check (code = upper(btrim(code)) and length(code) between 1 and 30),
  name text not null check (length(btrim(name)) between 1 and 150),
  is_active boolean not null default true,
  unique (id, department_id)
);

create table public.academic_terms (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  starts_on date not null,
  ends_on date not null,
  accepts_requests boolean not null default false,
  check (ends_on >= starts_on)
);

create table public.positions (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null unique,
  is_department_scoped boolean not null default false,
  is_active boolean not null default true
);

-- Three routing types plus an explicit exemption. Undergrad requests also
-- specify shiftee, transferee, or returnee on the request itself.
create table public.student_types (
  code text primary key,
  name text not null,
  clearance_required boolean not null,
  is_active boolean not null default true
);

create table public.reasons (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  label text not null unique,
  requires_other_text boolean not null default false,
  display_order integer not null unique check (display_order > 0),
  is_active boolean not null default true
);

create table public.profiles (
  id uuid primary key references auth.users(id) on delete restrict,
  full_name text not null check (length(btrim(full_name)) between 1 and 150),
  email text not null check (length(email) <= 254 and email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'),
  role text not null check (role in ('staff', 'registrar', 'admin')),
  position_id uuid references public.positions(id),
  department_id uuid references public.departments(id),
  is_active boolean not null default true,
  must_change_password boolean not null default true,
  created_at timestamptz not null default now(),
  check (role <> 'staff' or position_id is not null)
);

create table public.clearance_steps (
  id uuid primary key default gen_random_uuid(),
  student_type_code text not null references public.student_types(code),
  position_id uuid not null references public.positions(id),
  step_order integer not null check (step_order > 0),
  unique (student_type_code, step_order) deferrable initially deferred,
  unique (student_type_code, position_id) deferrable initially deferred
);

-- 2. Requests and their immutable routing snapshots -------------------------
create table public.clearance_requests (
  id uuid primary key default gen_random_uuid(),
  reference_code text not null unique default ('EVSU-' || upper(replace(gen_random_uuid()::text, '-', ''))),
  student_id text not null check (student_id = upper(btrim(student_id)) and length(student_id) between 3 and 40),
  student_name text not null check (length(btrim(student_name)) between 1 and 150),
  birthdate date not null check (birthdate between date '1900-01-01' and current_date),
  email text not null check (length(email) <= 254 and email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'),
  program_id uuid not null,
  department_id uuid not null references public.departments(id),
  academic_term_id uuid not null references public.academic_terms(id),
  student_type_code text not null references public.student_types(code),
  undergraduate_category text check (undergraduate_category in ('shiftee', 'transferee', 'returnee')),
  status text not null default 'submitted' check (status in (
    'submitted', 'in_progress', 'awaiting_final_confirmation', 'rejected', 'completed'
  )),
  current_step_order integer check (current_step_order > 0),
  rejection_stage text check (rejection_stage in ('verification', 'signatory', 'final_confirmation')),
  rejection_remarks text check (length(rejection_remarks) <= 2000),
  device_push_token text check (length(device_push_token) between 1 and 4096),
  privacy_consent boolean not null check (privacy_consent),
  privacy_notice_version text not null check (length(btrim(privacy_notice_version)) between 1 and 50),
  consented_at timestamptz not null default now(),
  registrar_verified_at timestamptz,
  registrar_verified_by uuid references public.profiles(id),
  completed_at timestamptz,
  completed_by uuid references public.profiles(id),
  submitted_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  resubmission_count integer not null default 0 check (resubmission_count >= 0),
  foreign key (program_id, department_id) references public.programs(id, department_id),
  check ((student_type_code = 'undergraduate') = (undergraduate_category is not null)),
  check ((status = 'rejected') = (rejection_stage is not null)),
  check (status <> 'rejected' or (rejection_remarks is not null and length(btrim(rejection_remarks)) > 0)),
  check ((status = 'completed') = (completed_at is not null)),
  check ((completed_at is null) = (completed_by is null)),
  check ((registrar_verified_at is null) = (registrar_verified_by is null)),
  check (status not in ('in_progress', 'awaiting_final_confirmation', 'completed') or registrar_verified_at is not null),
  check (status <> 'in_progress' or current_step_order is not null),
  check (status not in ('awaiting_final_confirmation', 'completed') or current_step_order is null)
);

-- Rejected requests remain active: resubmit them rather than opening a new one.
create unique index one_active_request_per_student_term
  on public.clearance_requests (student_id, academic_term_id)
  where status <> 'completed';
create index request_student_lookup on public.clearance_requests(student_id, birthdate);
create index request_analytics on public.clearance_requests(academic_term_id, program_id, undergraduate_category);
create index request_pending on public.clearance_requests(status, current_step_order);

create table public.clearance_approvals (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.clearance_requests(id) on delete restrict,
  step_order integer not null check (step_order > 0),
  position_id uuid not null references public.positions(id),
  position_name text not null,
  is_department_scoped boolean not null,
  status text not null default 'not_reached' check (status in ('not_reached', 'pending', 'approved', 'rejected')),
  acted_by uuid references public.profiles(id),
  acted_at timestamptz,
  remarks text check (length(remarks) <= 2000),
  unique (request_id, step_order),
  unique (request_id, position_id),
  check ((status in ('approved', 'rejected')) = (acted_by is not null)),
  check ((acted_by is null) = (acted_at is null)),
  check (status <> 'rejected' or (remarks is not null and length(btrim(remarks)) > 0))
);
create index approval_position on public.clearance_approvals(position_id, status, request_id);
alter table public.clearance_requests add constraint current_step_exists
  foreign key (id, current_step_order) references public.clearance_approvals(request_id, step_order)
  deferrable initially deferred;

create table public.exit_survey_responses (
  request_id uuid primary key references public.clearance_requests(id) on delete restrict,
  reason_id uuid not null references public.reasons(id),
  other_reason text check (length(other_reason) between 1 and 2000),
  destination_program_id uuid references public.programs(id),
  -- The destination department is obtained from programs.department_id.
  submitted_at timestamptz not null default now()
);
create index survey_reason on public.exit_survey_responses(reason_id);
create index survey_destination on public.exit_survey_responses(destination_program_id);

create table public.audit_log (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.clearance_requests(id),
  actor_id uuid references public.profiles(id),
  actor_role text not null check (actor_role in ('student', 'staff', 'registrar', 'admin')),
  action text not null check (action in ('submitted', 'verified', 'approved', 'rejected', 'confirmed', 'resubmitted')),
  step_order integer,
  remarks text check (length(remarks) <= 2000),
  occurred_at timestamptz not null default clock_timestamp(),
  check ((actor_role = 'student') = (actor_id is null))
);
create index audit_request on public.audit_log(request_id, occurred_at);

create table public.notification_log (
  id uuid primary key default gen_random_uuid(),
  request_id uuid references public.clearance_requests(id),
  profile_id uuid references public.profiles(id),
  channel text not null check (channel in ('email', 'push')),
  notification_type text not null check (notification_type in ('request_status', 'login_alert', 'pending_reminder')),
  recipient text not null,
  status text not null default 'queued' check (status in ('queued', 'sent', 'failed')),
  deduplication_key text not null unique,
  attempt_count integer not null default 0 check (attempt_count >= 0),
  last_error text,
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  check (request_id is not null or profile_id is not null),
  check ((status = 'sent') = (sent_at is not null))
);
create index notification_queue on public.notification_log(status, created_at);

-- A small internal throttle for ID + birthdate lookups. No raw ID is stored.
-- Not an identity check or a replacement for Edge/API rate limits and CAPTCHA.
create table clearance_private.student_lookup_limits (
  student_key text primary key,
  window_started_at timestamptz not null,
  attempts integer not null
);

-- 3. Seed the official offices, reasons, and the three flows ------------------
insert into public.positions(code, name, is_department_scoped) values
  ('saso', 'Head/SASO', false),
  ('librarian', 'Librarian Designate', false),
  ('accountant', 'Accountant Designate', false),
  ('department_head', 'Department Head', true),
  ('campus_director', 'Campus Director', false),
  ('sco_president', 'SCO President', false),
  ('ngp_coordinator', 'NGP Coordinator', false),
  ('oc_alumni_coordinator', 'EVSU-OC Alumni Coordinator', false),
  ('ssg_president', 'SSG President', false),
  ('alumni_coordinator', 'EVSU Alumni Coordinator', false);

insert into public.student_types(code, name, clearance_required) values
  ('graduating', 'Graduating', true),
  ('undergraduate', 'Undergrad (Transferee / Returnee / Shiftee)', true),
  ('alumni', 'Graduated / Alumni', true),
  ('regular_fhe', 'Regular non-graduating FHE-covered student', false);

insert into public.reasons(code, label, requires_other_text, display_order) values
  ('financial', 'Financial Difficulties', false, 1),
  ('academic', 'Academic/Course Difficulty', false, 2),
  ('personal', 'Personal/Relocation Reasons', false, 3),
  ('other', 'Other', true, 4);

insert into public.clearance_steps(student_type_code, position_id, step_order)
select seed.student_type_code, p.id, seed.step_order
from (values
  ('graduating', 'saso', 1), ('graduating', 'librarian', 2),
  ('graduating', 'accountant', 3), ('graduating', 'department_head', 4),
  ('graduating', 'campus_director', 5), ('graduating', 'sco_president', 6),
  ('graduating', 'ngp_coordinator', 7), ('graduating', 'oc_alumni_coordinator', 8),
  ('undergraduate', 'saso', 1), ('undergraduate', 'librarian', 2),
  ('undergraduate', 'accountant', 3), ('undergraduate', 'ssg_president', 4),
  ('undergraduate', 'department_head', 5), ('undergraduate', 'campus_director', 6),
  ('alumni', 'accountant', 1), ('alumni', 'alumni_coordinator', 2),
  ('alumni', 'department_head', 3)
) as seed(student_type_code, position_code, step_order)
join public.positions p on p.code = seed.position_code;

-- 4. Internal authorization helpers; never exposed as public RPCs ------------
create function clearance_private.actor_role()
returns text language sql stable security definer set search_path = '' as $$
  select role from public.profiles
  where id = (select auth.uid()) and is_active and not must_change_password;
$$;

create function clearance_private.can_read_request(p_request_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profiles p
    join public.clearance_requests r on r.id = p_request_id
    where p.id = (select auth.uid()) and p.is_active and not p.must_change_password
      and (
        p.role in ('registrar', 'admin') or (
          p.role = 'staff' and r.status = 'in_progress' and exists (
            select 1 from public.clearance_approvals a
            where a.request_id = r.id and a.step_order = r.current_step_order
              and a.status = 'pending' and a.position_id = p.position_id
              and (not a.is_department_scoped or p.department_id = r.department_id)
          )
        )
      )
  );
$$;

-- Reject department-head accounts without a department. A campus-wide officer
-- may still have a department affiliation; their authority is campus-wide.
create function clearance_private.validate_profile()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.role = 'staff' and exists (
    select 1 from public.positions where id = new.position_id and is_department_scoped
  ) and new.department_id is null then
    raise exception 'A department-scoped signatory must have a department.';
  end if;
  return new;
end;
$$;
create trigger validate_profile before insert or update on public.profiles
for each row execute function clearance_private.validate_profile();

-- Check the final state of all flow edits at COMMIT, allowing atomic reorders.
-- Alumni intentionally has no Campus Director (confirmed by the project owner).
create function clearance_private.validate_flows()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  t record;
  offices text[];
  head_index integer;
  director_index integer;
begin
  for t in select * from public.student_types loop
    select array_agg(p.code order by s.step_order) into offices
    from public.clearance_steps s join public.positions p on p.id = s.position_id
    where s.student_type_code = t.code;
    if not t.clearance_required then
      if offices is not null then raise exception 'Exempt types cannot have signatory steps.'; end if;
      continue;
    end if;
    if offices is null or exists (
      select 1 from (
        select step_order, row_number() over(order by step_order) as expected
        from public.clearance_steps where student_type_code = t.code
      ) q where q.step_order <> q.expected
    ) then raise exception 'Every required flow must have consecutive steps starting at 1.'; end if;
    head_index := array_position(offices, 'department_head');
    director_index := array_position(offices, 'campus_director');
    if t.code in ('graduating', 'undergraduate') and (head_index is null or director_index is null) then
      raise exception 'Graduating and Undergraduate require Department Head and Campus Director.';
    end if;
    if director_index is not null and (head_index is null or director_index <> head_index + 1) then
      raise exception 'Department Head must immediately precede Campus Director.';
    end if;
    if t.code = 'alumni' and (director_index is not null or head_index is null) then
      raise exception 'Alumni includes Department Head and excludes Campus Director.';
    end if;
    if t.code = 'graduating' and offices[cardinality(offices)-2:cardinality(offices)] <>
      array['sco_president', 'ngp_coordinator', 'oc_alumni_coordinator'] then
      raise exception 'Graduating must end with SCO President, NGP Coordinator, EVSU-OC Alumni Coordinator.';
    end if;
  end loop;
  return null;
end;
$$;
create constraint trigger validate_clearance_flows
after insert or update or delete on public.clearance_steps
deferrable initially deferred for each row execute function clearance_private.validate_flows();

-- Block mutation of historical audit entries, including accidental backend edits.
create function clearance_private.immutable_audit()
returns trigger language plpgsql set search_path = '' as $$
begin
  raise exception 'Audit entries are append-only.';
end;
$$;
create trigger audit_append_only before update or delete on public.audit_log
for each row execute function clearance_private.immutable_audit();
create trigger audit_no_truncate before truncate on public.audit_log
for each statement execute function clearance_private.immutable_audit();

-- 5. RLS and explicit privileges --------------------------------------------
-- Supabase may give new tables/functions broad default grants. Revoke those
-- explicitly; RLS alone is not a substitute for a narrow API surface.
do $$
declare table_name text;
begin
  foreach table_name in array array[
    'departments','programs','academic_terms','positions','student_types','reasons',
    'profiles','clearance_steps','clearance_requests','clearance_approvals',
    'exit_survey_responses','audit_log','notification_log'
  ] loop
    execute format('alter table public.%I enable row level security', table_name);
    execute format('revoke all on table public.%I from public, anon, authenticated', table_name);
    execute format('grant select on table public.%I to authenticated', table_name);
    execute format('grant all on table public.%I to service_role', table_name);
  end loop;
  foreach table_name in array array[
    'departments','programs','academic_terms','positions','student_types','reasons','clearance_steps'
  ] loop
    execute format('grant select on table public.%I to anon', table_name);
    execute format('create policy reference_read on public.%I for select to anon, authenticated using (true)', table_name);
    execute format('create policy admin_reference_insert on public.%I for insert to authenticated with check (clearance_private.actor_role() = ''admin'')', table_name);
    execute format('create policy admin_reference_update on public.%I for update to authenticated using (clearance_private.actor_role() = ''admin'') with check (clearance_private.actor_role() = ''admin'')', table_name);
    execute format('create policy admin_reference_delete on public.%I for delete to authenticated using (clearance_private.actor_role() = ''admin'')', table_name);
  end loop;
end;
$$;

-- Only non-sensitive dropdown/configuration tables have anonymous SELECT.
revoke update, delete, truncate on public.audit_log from service_role;
grant insert, update, delete on public.departments, public.programs,
  public.academic_terms, public.clearance_steps to authenticated;
-- Preserve stable office/reason/type codes used by constraints and reports.
grant insert on public.positions, public.reasons to authenticated;
grant update(name, is_active) on public.positions to authenticated;
grant update(label, display_order, is_active) on public.reasons to authenticated;
grant update(name, is_active) on public.student_types to authenticated;

create policy profiles_read on public.profiles for select to authenticated
using (id = (select auth.uid()) or clearance_private.actor_role() in ('admin', 'registrar'));
-- Auth creation, role changes, and password flags remain backend-only.
grant update(full_name, position_id, department_id, is_active) on public.profiles to authenticated;
create policy admin_profiles_update on public.profiles for update to authenticated
using (clearance_private.actor_role() = 'admin' and role in ('staff', 'registrar'))
with check (clearance_private.actor_role() = 'admin' and role in ('staff', 'registrar'));

create policy requests_read on public.clearance_requests for select to authenticated
using (clearance_private.can_read_request(id));
create policy approvals_read on public.clearance_approvals for select to authenticated
using (clearance_private.can_read_request(request_id));
create policy surveys_read on public.exit_survey_responses for select to authenticated
using (clearance_private.actor_role() in ('registrar', 'admin'));
create policy audit_read on public.audit_log for select to authenticated
using (clearance_private.can_read_request(request_id));
create policy notifications_read on public.notification_log for select to authenticated
using (clearance_private.actor_role() in ('registrar', 'admin'));

alter table clearance_private.student_lookup_limits enable row level security;
revoke all on clearance_private.student_lookup_limits from public, anon, authenticated;
-- No client write policies on requests, approvals, surveys, audit, notifications.
-- Mutations below use validated functions. Workers write notifications via service role.

-- RPC definitions and final function grants follow below.

-- 6. Student entry points ----------------------------------------------------
create function clearance_private.allow_student_lookup(p_student_id text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare hits integer;
begin
  insert into clearance_private.student_lookup_limits as limits
    (student_key, window_started_at, attempts)
  values (md5(upper(btrim(p_student_id))), clock_timestamp(), 1)
  on conflict (student_key) do update set
    attempts = case when limits.window_started_at < clock_timestamp() - interval '15 minutes'
      then 1 else least(limits.attempts + 1, 21) end,
    window_started_at = case when limits.window_started_at < clock_timestamp() - interval '15 minutes'
      then clock_timestamp() else limits.window_started_at end
  returning attempts into hits;
  return hits <= 20;
end;
$$;

-- Reused by initial submission and resubmission, keeping survey validation in
-- one place. All writes are inside the caller's database transaction.
create function clearance_private.save_exit_survey(
  p_request_id uuid, p_reason_id uuid, p_other_reason text, p_destination_program_id uuid
)
returns void language plpgsql security definer set search_path = '' as $$
declare
  req public.clearance_requests%rowtype;
  reason public.reasons%rowtype;
begin
  select * into strict req from public.clearance_requests where id = p_request_id;
  if req.undergraduate_category in ('shiftee', 'transferee') then
    select * into reason from public.reasons where id = p_reason_id and is_active;
    if not found then raise exception 'Choose an active exit survey reason.'; end if;
    if reason.requires_other_text and nullif(btrim(p_other_reason), '') is null then
      raise exception 'Explain your reason when choosing Other.';
    end if;
    if not reason.requires_other_text and nullif(btrim(p_other_reason), '') is not null then
      raise exception 'Custom reason text is only allowed for Other.';
    end if;
    if req.undergraduate_category = 'shiftee' then
      if p_destination_program_id is null or p_destination_program_id = req.program_id or not exists (
        select 1 from public.programs p join public.departments d on d.id = p.department_id
        where p.id = p_destination_program_id and p.is_active and d.is_active
      ) then raise exception 'Shiftees must choose a different active destination program.'; end if;
    elsif p_destination_program_id is not null then
      raise exception 'Destination program applies only to shiftees.';
    end if;
    insert into public.exit_survey_responses(request_id, reason_id, other_reason, destination_program_id)
    values (p_request_id, p_reason_id, nullif(btrim(p_other_reason), ''), p_destination_program_id)
    on conflict (request_id) do update set reason_id = excluded.reason_id,
      other_reason = excluded.other_reason, destination_program_id = excluded.destination_program_id,
      submitted_at = now();
  elsif p_reason_id is not null or p_other_reason is not null or p_destination_program_id is not null then
    raise exception 'Exit surveys apply only to shiftees and transferees.';
  end if;
end;
$$;

create function public.submit_clearance_request(
  p_student_id text,
  p_student_name text,
  p_birthdate date,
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
  if p_birthdate is null or p_birthdate > current_date or p_birthdate < date '1900-01-01' then
    raise exception 'Enter a valid birthdate.';
  end if;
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

  insert into public.clearance_requests(
    student_id, student_name, birthdate, email, program_id, department_id,
    academic_term_id, student_type_code, undergraduate_category,
    privacy_consent, privacy_notice_version, device_push_token, current_step_order
  ) values (
    upper(btrim(p_student_id)), btrim(p_student_name), p_birthdate, lower(btrim(p_email)),
    p_program_id, program_department, p_academic_term_id, p_student_type_code,
    p_undergraduate_category, true, btrim(p_privacy_notice_version),
    nullif(btrim(p_device_push_token), ''), 1
  ) returning * into req;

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

-- Returns status/history only, with no birthdate, email, push token, or staff IDs.
-- Both credentials are required on EVERY lookup, including completed requests.
-- A birthdate is low-entropy knowledge, not strong identity authentication.
create function public.get_student_clearance_history(p_student_id text, p_birthdate date)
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
    'program', p.name, 'academic_term', t.name, 'submitted_at', r.submitted_at,
    'registrar_verified_at', r.registrar_verified_at, 'completed_at', r.completed_at,
    'current_step_order', r.current_step_order, 'rejection_stage', r.rejection_stage,
    'rejection_remarks', r.rejection_remarks,
    'steps', (select coalesce(jsonb_agg(jsonb_build_object(
      'step_order', a.step_order, 'position', a.position_name, 'status', a.status,
      'acted_at', a.acted_at, 'remarks', a.remarks
    ) order by a.step_order), '[]'::jsonb) from public.clearance_approvals a where a.request_id = r.id),
    'history', (select coalesce(jsonb_agg(jsonb_build_object(
      'action', l.action, 'step_order', l.step_order, 'remarks', l.remarks, 'occurred_at', l.occurred_at
    ) order by l.occurred_at, l.id), '[]'::jsonb) from public.audit_log l where l.request_id = r.id)
  ) order by r.submitted_at desc), '[]'::jsonb) into result
  from public.clearance_requests r
  join public.programs p on p.id = r.program_id
  join public.academic_terms t on t.id = r.academic_term_id
  where r.student_id = upper(btrim(p_student_id)) and r.birthdate = p_birthdate;
  return jsonb_build_object('requests', result);
end;
$$;

-- Identity, type, term and origin program are fixed on resubmission: changing
-- those would invalidate earlier approvals. Corrections need Registrar review.
-- Name, email, push token, and survey answers can be corrected here.
create function public.resubmit_clearance_request(
  p_request_id uuid, p_student_id text, p_birthdate date,
  p_student_name text, p_email text, p_privacy_consent boolean, p_privacy_notice_version text,
  p_device_push_token text default null, p_reason_id uuid default null,
  p_other_reason text default null, p_destination_program_id uuid default null
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  req public.clearance_requests%rowtype;
  resumed_status text;
begin
  if p_student_id is null or length(btrim(p_student_id)) not between 3 and 40 or p_birthdate is null then
    return jsonb_build_object('accepted', false, 'message', 'Request unavailable.');
  end if;
  if not clearance_private.allow_student_lookup(p_student_id) then
    return jsonb_build_object('accepted', false, 'message', 'Request unavailable.');
  end if;
  select * into req from public.clearance_requests
  where id = p_request_id and student_id = upper(btrim(p_student_id)) and birthdate = p_birthdate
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

-- 7. The only staff/Registrar workflow write entry point ---------------------
-- Row locks prevent simultaneous approvals from advancing a request twice.
-- Admin management authority does not grant clearance approval authority.
create function public.act_on_clearance_request(p_request_id uuid, p_action text, p_remarks text default null)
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
      values (req.id, actor.id, actor.role, 'rejected', req.current_step_order, action_remarks);
  end if;
  select status into final_status from public.clearance_requests where id = req.id;
  return jsonb_build_object('request_id', req.id, 'status', final_status);
end;
$$;

-- Remove all inherited function access, then grant just the intended API.
-- This schema belongs exclusively to this migration; unrelated public functions
-- are deliberately not modified.
revoke all on all functions in schema clearance_private from public, anon, authenticated;
grant execute on function clearance_private.actor_role() to authenticated;
grant execute on function clearance_private.can_read_request(uuid) to authenticated;

revoke all on function public.submit_clearance_request(text,text,date,text,uuid,uuid,text,boolean,text,text,text,uuid,text,uuid) from public, anon, authenticated;
revoke all on function public.get_student_clearance_history(text,date) from public, anon, authenticated;
revoke all on function public.resubmit_clearance_request(uuid,text,date,text,text,boolean,text,text,uuid,text,uuid) from public, anon, authenticated;
revoke all on function public.act_on_clearance_request(uuid,text,text) from public, anon, authenticated;

grant execute on function public.submit_clearance_request(text,text,date,text,uuid,uuid,text,boolean,text,text,text,uuid,text,uuid) to anon, authenticated;
grant execute on function public.get_student_clearance_history(text,date) to anon, authenticated;
grant execute on function public.resubmit_clearance_request(uuid,text,date,text,text,boolean,text,text,uuid,text,uuid) to anon, authenticated;
grant execute on function public.act_on_clearance_request(uuid,text,text) to authenticated;

comment on table public.profiles is 'Staff-only accounts linked to Supabase Auth. Account creation and password flags are managed by a trusted Edge Function.';
comment on table public.clearance_approvals is 'Per-request signatory snapshot. Admin flow edits never rewrite historical or active requests.';
comment on table public.clearance_requests is 'Private student details. Anonymous users have no direct table access; use the restricted student RPCs.';
comment on function public.get_student_clearance_history(text,date) is 'Limited status history gated by exact Student ID and birthdate. Requires external abuse protection before public deployment.';

-- No invented department/program names or term dates: configure real campus
-- values before accepting requests. No pg_cron jobs or notification sending yet.
commit;
