-- Apply ONCE after migrations 001-017. Paste this entire file into SQL Editor.
-- Database phase only: no screens, automatic rejection, or completion rules change.
-- Changes are allowed in submitted/in_progress/awaiting_final_confirmation/rejected;
-- completed requests remain readable but cannot have deficiencies added/resolved.
begin;

-- Stable codes preserve INC validation even if an Admin renames a display label.
create table public.deficiency_types (
  code text primary key check (code ~ '^[a-z][a-z0-9_]{0,49}$'),
  name text not null unique check (length(btrim(name)) between 1 and 150),
  requires_academic_details boolean not null default false,
  is_active boolean not null default true,
  check (code <> 'inc' or requires_academic_details)
);
insert into public.deficiency_types(code, name, requires_academic_details) values
  ('inc', 'INC', true), ('unpaid_balance', 'Unpaid balance', false),
  ('unreturned_library_book', 'Unreturned library book', false),
  ('missing_requirement', 'Missing requirement', false), ('other', 'Other', false);

-- Admin-editable permissions per type, in addition to membership in a request's
-- SAVED flow. Initially all existing positions are permitted for all five types.
-- New types/positions require an Admin to explicitly add their permission rows.
create table public.deficiency_type_positions (
  type text not null references public.deficiency_types(code) on delete cascade,
  position_id uuid not null references public.positions(id) on delete cascade,
  primary key (type, position_id)
);
insert into public.deficiency_type_positions(type, position_id)
select t.code, p.id from public.deficiency_types t cross join public.positions p;

create table public.request_deficiencies (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.clearance_requests(id) on delete restrict,
  type text not null references public.deficiency_types(code) on delete restrict,
  subject_code text check (length(btrim(subject_code)) between 1 and 100),
  subject_title text check (length(btrim(subject_title)) between 1 and 300),
  term_received text check (length(btrim(term_received)) between 1 and 200),
  deadline date,
  -- Other deficiency types need a description (AGENTS.md), separate from remarks.
  description text check (length(btrim(description)) between 1 and 2000),
  remarks text not null check (length(btrim(remarks)) between 1 and 2000),
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default clock_timestamp(),
  resolved_at timestamptz,
  resolved_by uuid references public.profiles(id),
  unique (id, request_id),
  check ((resolved_at is null) = (resolved_by is null)),
  check (resolved_at is null or resolved_at >= created_at),
  check (type <> 'inc' or
    (subject_code is not null and subject_title is not null and term_received is not null))
);
create index deficiencies_request on public.request_deficiencies(request_id, created_at, id);
create index deficiencies_open_request on public.request_deficiencies(request_id, created_at, id)
  where resolved_at is null;

-- Separate from can_read_request: deficiency access covers ANY office in the
-- saved flow, not just the currently pending office. Department scope still applies.
create function clearance_private.can_read_deficiencies(p_request_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profiles p
    join public.clearance_requests r on r.id = p_request_id
    where p.id = (select auth.uid()) and p.is_active and not p.must_change_password
      and not clearance_private.is_password_recovery_session()
      and (p.role in ('admin', 'registrar') or (p.role = 'staff' and exists (
        select 1 from public.clearance_approvals a
        where a.request_id = r.id and a.position_id = p.position_id
          and (not a.is_department_scoped or p.department_id = r.department_id)
      )))
  );
$$;
revoke all on function clearance_private.can_read_deficiencies(uuid) from public, anon, authenticated;
grant execute on function clearance_private.can_read_deficiencies(uuid) to authenticated;

alter table public.deficiency_types enable row level security;
alter table public.deficiency_type_positions enable row level security;
alter table public.request_deficiencies enable row level security;
revoke all on public.deficiency_types, public.deficiency_type_positions,
  public.request_deficiencies from public, anon, authenticated, service_role;
grant select on public.deficiency_types, public.deficiency_type_positions,
  public.request_deficiencies to authenticated, service_role;
grant insert, delete on public.deficiency_types to authenticated;
grant update (name, requires_academic_details, is_active) on public.deficiency_types to authenticated;
grant insert, delete on public.deficiency_type_positions to authenticated;

create policy deficiency_types_read on public.deficiency_types for select to authenticated
  using (clearance_private.actor_role() in ('admin', 'registrar', 'staff'));
create policy deficiency_types_admin on public.deficiency_types for all to authenticated
  using (clearance_private.actor_role() = 'admin')
  with check (clearance_private.actor_role() = 'admin');
create policy deficiency_type_positions_read on public.deficiency_type_positions for select to authenticated
  using (clearance_private.actor_role() in ('admin', 'registrar', 'staff'));
create policy deficiency_type_positions_admin on public.deficiency_type_positions for all to authenticated
  using (clearance_private.actor_role() = 'admin')
  with check (clearance_private.actor_role() = 'admin');
create policy request_deficiencies_read on public.request_deficiencies for select to authenticated
  using (clearance_private.can_read_deficiencies(request_id));
-- No direct INSERT/UPDATE/DELETE grants or policies for request deficiencies.
-- Only the two validated RPCs below may mutate them, including for Admins.

alter table public.audit_log drop constraint audit_log_action_check;
alter table public.audit_log add constraint audit_log_action_check check (action in (
  'submitted', 'verified', 'approved', 'rejected', 'confirmed', 'resubmitted',
  'deficiency_added', 'deficiency_resolved'
));
alter table public.audit_log add column deficiency_id uuid;
alter table public.audit_log add constraint audit_deficiency_request_fk
  foreign key (deficiency_id, request_id) references public.request_deficiencies(id, request_id);
alter table public.audit_log add constraint audit_deficiency_action_check check (
  (action in ('deficiency_added', 'deficiency_resolved')) = (deficiency_id is not null)
);
alter table public.audit_log add constraint audit_deficiency_actor_remarks_check check (
  deficiency_id is null or (actor_id is not null and remarks is not null and length(btrim(remarks)) > 0)
);
drop policy audit_read on public.audit_log;
create policy audit_read on public.audit_log for select to authenticated using (
  case when deficiency_id is not null then clearance_private.can_read_deficiencies(request_id)
    else clearance_private.can_read_request(request_id) end
);

-- Notification allowlists are deliberate. Deficiency audit remarks never enter
-- the queue, event snapshots, emails, push text, or the staff notification inbox.
-- Existing lifecycle notifications and their deduplication remain unchanged.
drop trigger clearance_student_notification on public.audit_log;
create trigger clearance_student_notification after insert on public.audit_log
  for each row when (new.action in ('submitted','verified','approved','rejected','confirmed','resubmitted'))
  execute function clearance_private.queue_student_update();
drop trigger clearance_staff_notification on public.audit_log;
create trigger clearance_staff_notification after insert on public.audit_log
  for each row when (new.action in ('submitted','verified','approved','resubmitted'))
  execute function clearance_private.queue_staff_workflow_notifications();

-- Shared write guard. Lock the actor and request so a concurrent reassignment,
-- deactivation, rejection, or completion cannot race the permission/status check.
create function clearance_private.lock_deficiency_request(
  p_request_id uuid, p_expected_status text, p_remarks text
) returns public.profiles language plpgsql security definer set search_path = '' as $$
declare actor public.profiles%rowtype; req public.clearance_requests%rowtype;
begin
  select * into actor from public.profiles
    where id = (select auth.uid()) and is_active and not must_change_password for share;
  if not found or actor.role not in ('staff', 'registrar', 'admin')
    or clearance_private.is_password_recovery_session() then
    raise exception 'An active staff account with a changed password is required.';
  end if;
  if p_remarks is null or p_remarks !~ '[^[:space:]]'
    or length(btrim(p_remarks)) not between 1 and 2000 then
    raise exception 'Remarks are required (1-2000 characters).';
  end if;
  select * into req from public.clearance_requests where id = p_request_id for update;
  if not found or not clearance_private.can_read_deficiencies(req.id) then
    raise exception 'Request unavailable.';
  end if;
  if req.status not in ('submitted', 'in_progress', 'awaiting_final_confirmation', 'rejected') then
    raise exception 'Completed requests are read-only.';
  end if;
  if p_expected_status is distinct from req.status then
    raise exception 'The request status changed. Refresh before continuing.';
  end if;
  return actor;
end;
$$;
revoke all on function clearance_private.lock_deficiency_request(uuid,text,text)
  from public, anon, authenticated, service_role;

create function public.add_request_deficiency(
  p_request_id uuid, p_type text, p_remarks text, p_expected_status text,
  p_subject_code text default null, p_subject_title text default null,
  p_term_received text default null, p_deadline date default null,
  p_description text default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor public.profiles%rowtype; kind public.deficiency_types%rowtype;
  item public.request_deficiencies%rowtype;
begin
  actor := clearance_private.lock_deficiency_request(p_request_id, p_expected_status, p_remarks);
  select * into kind from public.deficiency_types where code = p_type and is_active for share;
  if not found then raise exception 'Choose an active deficiency type.'; end if;
  if actor.role = 'staff' then
    perform 1 from public.deficiency_type_positions
      where type = kind.code and position_id = actor.position_id for share;
    if not found then raise exception 'Your position is not permitted for this deficiency type.'; end if;
  end if;
  if kind.requires_academic_details and (
    coalesce(p_subject_code, '') !~ '[^[:space:]]' or coalesce(p_subject_title, '') !~ '[^[:space:]]'
    or coalesce(p_term_received, '') !~ '[^[:space:]]'
  ) then raise exception 'Subject code, subject title, and term received are required.'; end if;
  if not kind.requires_academic_details and coalesce(p_description, '') !~ '[^[:space:]]' then
    raise exception 'A description is required for this deficiency type.';
  end if;
  insert into public.request_deficiencies(request_id, type, subject_code, subject_title,
    term_received, deadline, description, remarks, created_by)
  values (p_request_id, kind.code, nullif(btrim(p_subject_code), ''), nullif(btrim(p_subject_title), ''),
    nullif(btrim(p_term_received), ''), p_deadline, nullif(btrim(p_description), ''), btrim(p_remarks), actor.id)
  returning * into item;
  insert into public.audit_log(request_id, actor_id, actor_role, action, remarks, occurred_at, deficiency_id)
  values (item.request_id, actor.id, actor.role, 'deficiency_added', item.remarks, item.created_at, item.id);
  return jsonb_build_object('deficiency_id', item.id, 'request_id', item.request_id, 'created_at', item.created_at);
end;
$$;

create function public.resolve_request_deficiency(
  p_deficiency_id uuid, p_remarks text, p_expected_status text
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  request_id uuid; actor public.profiles%rowtype; item public.request_deficiencies%rowtype;
  action_at timestamptz;
begin
  select d.request_id into request_id from public.request_deficiencies d where d.id = p_deficiency_id;
  -- Same response for nonexistent and inaccessible IDs; request authorization is
  -- evaluated before returning any deficiency content.
  actor := clearance_private.lock_deficiency_request(request_id, p_expected_status, p_remarks);
  select * into item from public.request_deficiencies where id = p_deficiency_id for update;
  if not found then raise exception 'Request unavailable.'; end if;
  if item.resolved_at is not null then raise exception 'This deficiency is already resolved.'; end if;
  if actor.role = 'staff' then
    perform 1 from public.deficiency_type_positions
      where type = item.type and position_id = actor.position_id for share;
    if not found then raise exception 'Your position is not permitted for this deficiency type.'; end if;
  end if;
  -- Deactivating a type prevents NEW entries, but existing entries can be resolved.
  action_at := clock_timestamp();
  update public.request_deficiencies set resolved_at = action_at, resolved_by = actor.id
    where id = item.id;
  insert into public.audit_log(request_id, actor_id, actor_role, action, remarks, occurred_at, deficiency_id)
  values (item.request_id, actor.id, actor.role, 'deficiency_resolved', btrim(p_remarks), action_at, item.id);
  return jsonb_build_object('deficiency_id', item.id, 'request_id', item.request_id, 'resolved_at', action_at);
end;
$$;

create function public.list_request_deficiencies(p_request_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  if not clearance_private.can_read_deficiencies(p_request_id) then
    raise exception 'Request unavailable.';
  end if;
  -- Staff can review open and resolved entries, including on completed requests.
  select coalesce(jsonb_agg(to_jsonb(d) || jsonb_build_object('type_name', t.name)
    order by d.created_at, d.id), '[]'::jsonb) into result
    from public.request_deficiencies d join public.deficiency_types t on t.code = d.type
    where d.request_id = p_request_id;
  return jsonb_build_object('deficiencies', result);
end;
$$;

revoke all on function public.add_request_deficiency(uuid,text,text,text,text,text,text,date,text),
  public.resolve_request_deficiency(uuid,text,text), public.list_request_deficiencies(uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.add_request_deficiency(uuid,text,text,text,text,text,text,date,text),
  public.resolve_request_deficiency(uuid,text,text), public.list_request_deficiencies(uuid) to authenticated;

-- Keep the existing credential check, throttle (20 attempts / 15 minutes per
-- normalized Student ID), response shape, and timeline. Add ONLY open entries.
-- No staff IDs, names, photos, resolved entries, or resolution remarks go to students.
create or replace function public.get_student_clearance_history(p_student_id text, p_birthdate date)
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
  where r.student_id = upper(btrim(p_student_id)) and r.birthdate = p_birthdate;
  return jsonb_build_object('requests', result);
end;
$$;
revoke all on function public.get_student_clearance_history(text,date) from public, anon, authenticated;
grant execute on function public.get_student_clearance_history(text,date) to anon, authenticated;

-- Request-list queries and analytics/CSV sources remain unchanged. No deficiency
-- columns are added to those sources. Notification delivery never reads this table.
notify pgrst, 'reload schema';
commit;
