-- Short reference codes for NEW requests. Apply after migrations 001-003.
-- Paste this WHOLE file into the Supabase SQL Editor and click Run.
-- Atomic and safe to rerun. No existing row or reference code is changed.
begin;

-- 32 equally likely characters: digits 2-9 and letters excluding I and O.
-- The first 40 bits of a random UUID contain no fixed version/variant bits.
-- Encoding five bits per character gives eight characters, without an extension.
create or replace function clearance_private.generate_reference_code()
returns text
language plpgsql volatile
set search_path = ''
as $$
declare
  alphabet constant text := '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  random_bits bigint := (
    'x' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 10)
  )::bit(40)::bigint;
  code text := 'EVSU-';
begin
  for character_index in 1..8 loop
    code := code || substr(alphabet, (random_bits & 31)::integer + 1, 1);
    random_bits := random_bits >> 5;
  end loop;
  return code;
end;
$$;

-- This helper runs through the owner-backed submission RPC, not as a public API.
revoke all on function clearance_private.generate_reference_code()
  from public, anon, authenticated;
grant execute on function clearance_private.generate_reference_code() to service_role;

-- Changing a DEFAULT affects future INSERTs only. Keep the existing TEXT column
-- and UNIQUE constraint so older long references remain valid and unique too.
alter table public.clearance_requests
  alter column reference_code set default clearance_private.generate_reference_code();

create or replace function public.submit_clearance_request(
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

  -- The existing UNIQUE constraint arbitrates collisions, including concurrent
  -- submissions. Retry only reference collisions; a duplicate active student
  -- request still reaches the original generic error handler below.
  for attempt in 1..10 loop
    insert into public.clearance_requests(
      student_id, student_name, birthdate, email, program_id, department_id,
      academic_term_id, student_type_code, undergraduate_category,
      privacy_consent, privacy_notice_version, device_push_token, current_step_order
    ) values (
      upper(btrim(p_student_id)), btrim(p_student_name), p_birthdate, lower(btrim(p_email)),
      p_program_id, program_department, p_academic_term_id, p_student_type_code,
      p_undergraduate_category, true, btrim(p_privacy_notice_version),
      nullif(btrim(p_device_push_token), ''), 1
    ) on conflict (reference_code) do nothing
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

-- CREATE OR REPLACE preserves the submission function's existing grants.
-- RLS, history and resubmission already use UUIDs / Student ID + birthdate.
-- They return the stored reference verbatim and accept both generations as-is.
-- No short-format CHECK constraint or backfill is added to existing rows.
comment on function clearance_private.generate_reference_code() is
  'New EVSU-XXXXXXXX reference candidate; submission retries conflicts against the unique index.';

commit;
