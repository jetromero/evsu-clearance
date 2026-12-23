-- Run ONCE, as postgres, after 022. Existing IDs and audit links are preserved.
begin;
lock table public.clearance_requests,public.request_deficiencies in access exclusive mode;
-- Do not silently revoke already-issued clearances or resolve old issues.
do $$ begin
  if exists(select 1 from public.request_deficiencies h join public.clearance_requests r
    on r.id=h.request_id where h.resolved_at is null and r.completed_at is not null) then
    raise exception 'Completed requests have unresolved legacy deficiencies. Review these records with the Registrar before applying this migration.';
  end if;
end $$;

alter table public.deficiency_types rename to hold_types;
alter table public.request_deficiencies rename to request_holds;
-- Stable text IDs retain the existing configured INC/type permissions.
alter table public.hold_types add column id text generated always as (code) stored unique;
alter table public.request_holds
  add column type_id text generated always as (type) stored,
  add column comment_id uuid,
  add column days_to_comply integer check (days_to_comply between 0 and 3650),
  add column due_at timestamptz,
  add column requires_proof boolean not null default false,
  add column resolution_note text check (length(btrim(resolution_note)) between 1 and 2000);

create table public.request_comments (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.clearance_requests(id),
  step_id uuid references public.clearance_approvals(id),
  author uuid not null references public.profiles(id),
  body text not null check (body ~ '[^[:space:]]' and length(btrim(body)) between 1 and 2000),
  created_at timestamptz not null default clock_timestamp(),
  unique(id,request_id)
);
create index comments_request on public.request_comments(request_id,created_at);
alter table public.request_comments enable row level security;
revoke all on public.request_comments from public,anon,authenticated,service_role;
grant select on public.request_comments to authenticated;
create policy comments_flow_read on public.request_comments for select to authenticated
  using (clearance_private.can_read_deficiencies(request_id));

-- Backfill WITHOUT sending old notifications or inventing historical actions.
insert into public.request_comments(id,request_id,author,body,created_at)
  select id,request_id,created_by,remarks,created_at from public.request_holds;
update public.request_holds h set comment_id=id,
  due_at=(deadline::timestamp + interval '1 day' - interval '1 second') at time zone 'Asia/Manila',
  resolution_note=(select l.remarks from public.audit_log l where l.deficiency_id=h.id
    and l.action='deficiency_resolved' order by occurred_at desc limit 1);
alter table public.request_holds alter column comment_id set not null;
alter table public.request_holds add unique(comment_id);
alter table public.request_holds add foreign key(comment_id,request_id)
  references public.request_comments(id,request_id);

-- Existing RPC bodies, uploads and older clients continue using these names.
create view public.deficiency_types with(security_invoker=true) as
  select code,name,requires_academic_details,is_active from public.hold_types;
create view public.request_deficiencies with(security_invoker=true) as
  select id,request_id,type,subject_code,subject_title,term_received,deadline,
    description,remarks,created_by,created_at,resolved_at,resolved_by from public.request_holds;
revoke all on public.deficiency_types,public.request_deficiencies from public,anon,authenticated,service_role;
grant select on public.deficiency_types,public.request_deficiencies to authenticated,service_role;
grant insert,delete on public.deficiency_types to authenticated;
grant update(name,requires_academic_details,is_active) on public.deficiency_types to authenticated;
-- Renaming retains the existing RLS and Admin-only option-editing policies.

alter table public.audit_log add column comment_id uuid references public.request_comments(id);
alter table public.audit_log drop constraint audit_log_action_check;
alter table public.audit_log add constraint audit_log_action_check check(action in (
 'submitted','verified','approved','rejected','confirmed','resubmitted',
 'deficiency_added','deficiency_resolved','comment_added','attachment_uploaded',
 'attachment_removed','attachment_expired','attachment_abandoned','attachment_viewed'));
drop policy audit_read on public.audit_log;
create policy audit_read on public.audit_log for select to authenticated using (
  case when deficiency_id is not null or attachment_id is not null or comment_id is not null
    then clearance_private.can_read_deficiencies(request_id)
    else clearance_private.can_read_request(request_id) end);
alter table public.in_app_notifications drop constraint in_app_notifications_type_check;
alter table public.in_app_notifications add constraint in_app_notifications_type_check check(type in (
 'new_request','ready_for_confirmation','request_resubmitted','step_reached',
 'overdue_reminder','student_proof_uploaded','request_note'));

create function clearance_private.comment_recorded() returns trigger
language plpgsql security definer set search_path='' as $$
declare person record; message constant text := 'A signatory added a note. Open the system to view it';
begin
  if new.step_id is not null and not exists(select 1 from public.clearance_approvals
    where id=new.step_id and request_id=new.request_id) then raise exception 'Step belongs to another request.'; end if;
  insert into public.audit_log(request_id,actor_id,actor_role,action,comment_id)
    select new.request_id,p.id,p.role,'comment_added',new.id from public.profiles p where p.id=new.author;
  -- Fixed text only; no comment body, hold type, deadlines or academic details.
  insert into public.notification_log(request_id,channel,notification_type,recipient,
    deduplication_key,title,body,student_email)
    select r.id,'email','request_status',r.email,'note:'||new.id||':email',
      'Clearance request note',message,jsonb_build_object('action','note_added',
      'reference',r.reference_code,'role',null,'step',null,'total',0,'next_role',null)
    from public.clearance_requests r where r.id=new.request_id;
  for person in select p.id from public.profiles p join public.clearance_requests r on r.id=new.request_id
    where p.is_active and not p.must_change_password and p.id<>new.author
    and (p.role in ('admin','registrar') or (p.role='staff' and exists(
      select 1 from public.clearance_approvals a where a.request_id=r.id
      and a.position_id=p.position_id and (not a.is_department_scoped or p.department_id=r.department_id))))
  loop
    insert into public.in_app_notifications(recipient_profile_id,type,title,body,request_id,event_key)
      values(person.id,'request_note','Clearance request note',message,new.request_id,'note:'||new.id);
    perform clearance_private.queue_notification('note:'||new.id||':'||person.id,
      'request_status','Clearance request note',message,person.id,new.request_id);
  end loop;
  return new;
end;
$$;
create trigger comment_recorded after insert on public.request_comments
  for each row execute function clearance_private.comment_recorded();

-- All hold writers, including the legacy RPC, acquire the parent lock. The
-- completion update acquires the same lock, preventing concurrent completion.
create function clearance_private.hold_write_guard() returns trigger
language plpgsql security definer set search_path='' as $$
declare req public.clearance_requests%rowtype;
begin
  select * into req from public.clearance_requests where id=new.request_id for update;
  if new.resolved_at is null and req.completed_at is not null then
    raise exception 'Completed requests cannot have open holds.'; end if;
  if tg_op='INSERT' then
    insert into public.request_comments(request_id,author,body,created_at)
      values(new.request_id,new.created_by,new.remarks,new.created_at) returning id into new.comment_id;
  end if;
  new.due_at:=case when new.days_to_comply is not null
    then new.created_at + new.days_to_comply * interval '24 hours'
    else (new.deadline::timestamp+interval '1 day'-interval '1 second') at time zone 'Asia/Manila' end;
  return new;
end;
$$;
create trigger hold_write_guard before insert or update on public.request_holds
  for each row execute function clearance_private.hold_write_guard();

create function clearance_private.block_completion_with_holds() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if (new.status='completed' or new.completed_at is not null) and exists(
    select 1 from public.request_holds where request_id=new.id and resolved_at is null) then
    raise exception 'Resolve every open hold before final confirmation. No QR can be issued.';
  end if;
  return new;
end;
$$;
create trigger block_completion_with_holds before insert or update on public.clearance_requests
  for each row execute function clearance_private.block_completion_with_holds();

create function public.add_request_comment(p_request_id uuid,p_body text,p_step_id uuid default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor public.profiles%rowtype; item public.request_comments%rowtype;
begin
  select * into actor from public.profiles where id=auth.uid() and is_active and not must_change_password for share;
  if not found or clearance_private.is_password_recovery_session() then raise exception 'Request unavailable.'; end if;
  perform 1 from public.clearance_requests where id=p_request_id for update;
  if not clearance_private.can_read_deficiencies(p_request_id) then raise exception 'Request unavailable.'; end if;
  insert into public.request_comments(request_id,step_id,author,body)
    values(p_request_id,p_step_id,actor.id,btrim(p_body)) returning * into item;
  return to_jsonb(item);
end;
$$;

create function public.add_request_hold(p_request_id uuid,p_type_id text,p_body text,p_expected_status text,
  p_subject_code text default null,p_subject_title text default null,p_term_received text default null,
  p_days_to_comply integer default null,p_requires_proof boolean default false)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb; item public.request_holds%rowtype;
begin
  result:=public.add_request_deficiency(p_request_id,p_type_id,p_body,p_expected_status,
    p_subject_code,p_subject_title,p_term_received,null,p_body);
  update public.request_holds set days_to_comply=p_days_to_comply,requires_proof=p_requires_proof
    where id=(result->>'deficiency_id')::uuid returning * into item;
  return to_jsonb(item);
end;
$$;

create or replace function public.resolve_request_deficiency(p_deficiency_id uuid,p_remarks text,p_expected_status text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare item public.request_holds%rowtype; actor public.profiles%rowtype; req public.clearance_requests%rowtype;
begin
  select * into actor from public.profiles where id=auth.uid() and is_active and not must_change_password for share;
  if not found or actor.role not in ('staff','registrar','admin') or clearance_private.is_password_recovery_session()
    then raise exception 'Request unavailable.'; end if;
  select * into item from public.request_holds where id=p_deficiency_id;
  if not found or (actor.id<>item.created_by and actor.role not in ('registrar','admin'))
    then raise exception 'Only the creator, Registrar or Admin can resolve this hold.'; end if;
  select * into req from public.clearance_requests where id=item.request_id for update;
  if req.status is distinct from p_expected_status then raise exception 'The request status changed. Refresh before continuing.'; end if;
  select * into item from public.request_holds where id=p_deficiency_id for update;
  if item.resolved_at is not null then raise exception 'This hold is already resolved.'; end if;
  if p_remarks is null or p_remarks !~ '[^[:space:]]' or length(btrim(p_remarks)) not between 1 and 2000
    then raise exception 'A resolution note is required (1-2000 characters).'; end if;
  update public.request_holds set resolved_at=clock_timestamp(),resolved_by=actor.id,resolution_note=btrim(p_remarks)
    where id=item.id returning * into item;
  insert into public.audit_log(request_id,actor_id,actor_role,action,remarks,deficiency_id)
    values(item.request_id,actor.id,actor.role,'deficiency_resolved',btrim(p_remarks),item.id);
  return to_jsonb(item);
end;
$$;
create function public.resolve_request_hold(p_hold_id uuid,p_resolution_note text,p_expected_status text)
returns jsonb language sql security definer set search_path='' as $$
  select public.resolve_request_deficiency(p_hold_id,p_resolution_note,p_expected_status);
$$;
-- Existing review_signatory_clearance_request / act_on_clearance_request('approve')
-- already preserve holds. Keep their role, pending-step and order checks intact.

alter function public.student_lookup_reference(text,text,text) set schema clearance_private;
alter function clearance_private.student_lookup_reference(text,text,text) rename to lookup_before_holds;
revoke all on function clearance_private.lookup_before_holds(text,text,text) from public,anon,authenticated,service_role;
create function public.student_lookup_reference(p_reference text,p_ip_hash text,p_device_hash text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb; rows jsonb;
begin
  result:=clearance_private.lookup_before_holds(p_reference,p_ip_hash,p_device_hash);
  select coalesce(jsonb_agg(r || jsonb_build_object(
    'qr_eligible',r->>'status'='completed' and not exists(select 1 from public.request_holds h
      where h.request_id=(r->>'request_id')::uuid and h.resolved_at is null),
    'comments',(select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'step_id',c.step_id,
      'body',c.body,'created_at',c.created_at) order by c.created_at,c.id),'[]'::jsonb)
      from public.request_comments c where c.request_id=(r->>'request_id')::uuid),
    'holds',(select coalesce(jsonb_agg(jsonb_build_object('id',h.id,'comment_id',h.comment_id,
      'type_id',h.type_id,'type_name',t.name,'subject_code',h.subject_code,'subject_title',h.subject_title,
      'term_received',h.term_received,'days_to_comply',h.days_to_comply,'due_at',h.due_at,
      'days_left',case when h.resolved_at is null then ceil(extract(epoch from(h.due_at-clock_timestamp()))/86400)::integer end,
      'requires_proof',h.requires_proof,'resolved_at',h.resolved_at,'resolution_note',h.resolution_note)
      order by h.created_at,h.id),'[]'::jsonb) from public.request_holds h join public.hold_types t on t.code=h.type
      where h.request_id=(r->>'request_id')::uuid)
  )),'[]'::jsonb) into rows from jsonb_array_elements(result->'requests') r;
  return result || jsonb_build_object('requests',rows);
end;
$$;
revoke all on function public.student_lookup_reference(text,text,text) from public,anon,authenticated;
grant execute on function public.student_lookup_reference(text,text,text) to service_role;
revoke all on function public.add_request_comment(uuid,text,uuid),
 public.add_request_hold(uuid,text,text,text,text,text,text,integer,boolean),
 public.resolve_request_hold(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.add_request_comment(uuid,text,uuid),
 public.add_request_hold(uuid,text,text,text,text,text,text,integer,boolean),
 public.resolve_request_hold(uuid,text,text) to authenticated;
revoke all on function clearance_private.comment_recorded(),clearance_private.hold_write_guard(),
 clearance_private.block_completion_with_holds() from public,anon,authenticated,service_role;
notify pgrst,'reload schema';
commit;
