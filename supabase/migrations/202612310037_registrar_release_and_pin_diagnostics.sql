-- Apply after 036. Keep PIN expiry, attempts, binding and the global cooldown.
begin;

create table public.approval_pin_diagnostics (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default clock_timestamp(),
  actor_id uuid, request_id uuid,
  action text check (action in ('verify','approve','confirm','release')),
  stage text not null check (length(stage) <= 40),
  provider text not null check (provider in ('smtp','resend','invalid')),
  reason text not null check (reason ~ '^[a-zA-Z0-9_]{1,100}$'),
  sqlstate text check (sqlstate ~ '^[a-zA-Z0-9_]{1,100}$'),
  http_status integer
);
alter table public.approval_pin_diagnostics enable row level security;
revoke all on public.approval_pin_diagnostics from public,anon,authenticated,service_role;
grant select on public.approval_pin_diagnostics to authenticated;
grant insert on public.approval_pin_diagnostics to service_role;
grant usage on sequence public.approval_pin_diagnostics_id_seq to service_role;
create policy approval_pin_diagnostics_admin on public.approval_pin_diagnostics
 for select to authenticated using (clearance_private.actor_role()='admin');

-- Registrar has no signatory position. Reuse the existing Admin delegation
-- form, revocation, dates and setup audit, explicitly limiting this scope to Release.
alter table public.delegations alter column position_id drop not null;
alter table public.delegations add column scope text not null default 'position'
 check (scope in ('position','registrar_release'));
alter table public.delegations add constraint delegation_scope_position check (
 (scope='position' and position_id is not null) or
 (scope='registrar_release' and position_id is null and department_id is null));

-- Returns the Registrar represented by the caller, including oneself. Admin
-- never qualifies, even if an old or manually-created delegation names Admin.
create function clearance_private.release_registrar(p_user uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare actor public.profiles%rowtype; represented uuid;
begin
 select * into actor from public.profiles where id=p_user and is_active
   and not must_change_password for share;
 if not found or actor.role not in ('registrar','staff') then return null; end if;
 if actor.role='registrar' then return actor.id; end if;
 select owner.id into represented from public.delegations d
 join public.profiles owner on owner.id=d.delegator_profile_id
 where d.scope='registrar_release' and d.delegate_profile_id=actor.id
   and d.revoked_at is null and d.starts_at<=clock_timestamp() and d.ends_at>clock_timestamp()
   and owner.role='registrar' and owner.is_active and not owner.must_change_password
 order by d.starts_at desc,d.id limit 1 for share of d,owner;
 return represented;
end;
$$;
revoke all on function clearance_private.release_registrar(uuid) from public,anon,authenticated,service_role;

create function public.can_release_clearances() returns boolean
language plpgsql security definer set search_path='' as $$
begin
 if clearance_private.actor_role() is null then return false; end if;
 return clearance_private.release_registrar(auth.uid()) is not null;
end;
$$;
revoke all on function public.can_release_clearances() from public,anon,authenticated,service_role;
grant execute on function public.can_release_clearances() to authenticated;

-- The QR route supplies private details through its protected RPC. Delegates
-- need only the existing release-status view, not general Registrar queues.
drop policy releases_read on public.releases;
create policy releases_read on public.releases for select to authenticated
 using (clearance_private.actor_role() in ('admin','registrar') or public.can_release_clearances());

create or replace function public.create_delegation(p_position_id uuid,p_delegator_profile_id uuid,
 p_delegate_profile_id uuid,p_starts_at timestamptz,p_ends_at timestamptz)
returns uuid language plpgsql security definer set search_path='' as $$
declare owner public.profiles%rowtype; recipient public.profiles%rowtype;
 office public.positions%rowtype; item uuid; role text:=clearance_private.actor_role();
begin
 if role is null or (role<>'admin' and (role<>'staff' or auth.uid() is distinct from p_delegator_profile_id
   or not coalesce((select value='true'::jsonb from public.app_settings where key='allow_self_delegation'),false)))
 then raise exception 'Delegation unavailable.'; end if;
 -- Same serialization lock as position reassignment. Profile locks also serialize
 -- with account deactivation and approvals. Never grant a delegation of a delegation.
 perform pg_advisory_xact_lock(20261102,11);
 perform 1 from public.profiles where id in (auth.uid(),p_delegator_profile_id,p_delegate_profile_id) order by id for share;
 if clearance_private.actor_role() is distinct from role then raise exception 'Delegation unavailable.'; end if;
 select * into owner from public.profiles where id=p_delegator_profile_id;
 select * into recipient from public.profiles where id=p_delegate_profile_id;
 -- A NULL position explicitly requests Registrar release coverage, Admin-only.
 if p_position_id is null then
   if role<>'admin' or owner.id is null or recipient.id is null or owner.id=recipient.id
     or owner.role<>'registrar' or recipient.role<>'staff'
     or not owner.is_active or not recipient.is_active
     or owner.must_change_password or recipient.must_change_password then
     raise exception 'Choose an active Registrar and signatory with completed password setup.';
   end if;
   if p_starts_at is null or p_ends_at is null or not isfinite(p_starts_at) or not isfinite(p_ends_at)
     or p_ends_at<=p_starts_at or p_ends_at<=clock_timestamp() then raise exception 'Choose a valid future end time.'; end if;
   if exists(select 1 from public.delegations where scope='registrar_release'
     and delegator_profile_id=owner.id and revoked_at is null
     and starts_at<p_ends_at and ends_at>p_starts_at) then raise exception 'Registrar already has a delegation during that window.'; end if;
   insert into public.delegations(scope,position_id,delegator_profile_id,delegate_profile_id,starts_at,ends_at,created_by)
     values('registrar_release',null,owner.id,recipient.id,p_starts_at,p_ends_at,auth.uid()) returning id into item;
   return item;
 end if;
 select * into office from public.positions where id=p_position_id and is_active for share;
 if not found then raise exception 'Choose an active position.'; end if;
 if owner.id is null or recipient.id is null or owner.id=recipient.id
   or owner.role<>'staff' or recipient.role<>'staff' or not owner.is_active or not recipient.is_active
   or owner.must_change_password or recipient.must_change_password
   or owner.position_id is distinct from p_position_id or recipient.position_id is null
 then raise exception 'Choose active signatories with completed password setup and the position owner.'; end if;
 if p_starts_at is null or p_ends_at is null or not isfinite(p_starts_at) or not isfinite(p_ends_at)
   or p_ends_at<=p_starts_at or p_ends_at<=clock_timestamp() then raise exception 'Choose a valid future end time.'; end if;
 if office.is_department_scoped and owner.department_id is null then raise exception 'Position requires a department.'; end if;
 if exists(select 1 from public.delegations d where d.position_id=p_position_id
   and d.department_id is not distinct from case when office.is_department_scoped then owner.department_id else null end
   and d.revoked_at is null and d.starts_at<p_ends_at and d.ends_at>p_starts_at)
 then raise exception 'This position already has a delegation during that window.'; end if;
 insert into public.delegations(position_id,delegator_profile_id,delegate_profile_id,department_id,starts_at,ends_at,created_by)
 values(p_position_id,owner.id,recipient.id,case when office.is_department_scoped then owner.department_id else null end,
 p_starts_at,p_ends_at,auth.uid()) returning id into item;
 return item;
end;
$$;

create or replace function clearance_private.revoke_departed_delegations() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if new.role is distinct from old.role or new.must_change_password is distinct from old.must_change_password or new.position_id is distinct from old.position_id or new.department_id is distinct from old.department_id
   or (old.is_active and not new.is_active) then
   update public.delegations set revoked_at=clock_timestamp(),revoked_by=auth.uid()
     where revoked_at is null and (delegator_profile_id=new.id or
       (delegate_profile_id=new.id and not new.is_active));
 end if;
 return new;
end;
$$;

create or replace function clearance_private.approval_authority(p_user uuid,p_request uuid,p_action text)
returns uuid language plpgsql security definer set search_path='' as $$
declare actor public.profiles%rowtype; req public.clearance_requests%rowtype;
 step public.clearance_approvals%rowtype; delegated uuid;
begin
 select * into actor from public.profiles where id=p_user and is_active and not must_change_password for share;
 if not found then raise exception 'Action unavailable.'; end if;
 select * into req from public.clearance_requests where id=p_request for update;
 if not found then raise exception 'Action unavailable.'; end if;
 if p_action='verify' then
   if actor.role<>'registrar' or req.status<>'submitted' then raise exception 'Action unavailable.'; end if;
 elsif p_action='approve' or (p_action='reject' and actor.role='staff') then
   if actor.role<>'staff' or req.status<>'in_progress' then raise exception 'Action unavailable.'; end if;
   select * into step from public.clearance_approvals where request_id=req.id and step_order=req.current_step_order and status='pending';
   if not found or exists(select 1 from public.clearance_approvals where request_id=req.id and step_order<step.step_order and status<>'approved') then raise exception 'Action unavailable.'; end if;
   if actor.position_id=step.position_id and (not step.is_department_scoped or actor.department_id=req.department_id) then return null; end if;
   select d.profile_id into delegated from public.position_delegations d join public.profiles owner on owner.id=d.profile_id
   where d.delegate_id=actor.id and d.position_id=step.position_id
     and d.revoked_at is null and d.starts_at<=clock_timestamp() and d.ends_at>clock_timestamp()
     and owner.is_active and owner.role='staff' and owner.position_id=d.position_id
     and (not step.is_department_scoped or (d.department_id=req.department_id and owner.department_id=req.department_id))
   order by d.starts_at desc,d.id limit 1 for share of d,owner;
   if delegated is null then raise exception 'Action unavailable.'; end if;
   return delegated;
 elsif p_action='confirm' then
   if actor.role<>'registrar' or req.status<>'awaiting_final_confirmation' then raise exception 'Action unavailable.'; end if;
   if exists(select 1 from public.clearance_approvals where request_id=req.id and status<>'approved') or
     not exists(select 1 from public.clearance_approvals where request_id=req.id) then raise exception 'Action unavailable.'; end if;
 elsif p_action='release' then
   delegated:=clearance_private.release_registrar(p_user);
   if delegated is null then raise exception 'Action unavailable.' using detail='release_registrar_required'; end if;
   if req.status<>'completed' then raise exception 'Action unavailable.' using detail='release_not_completed'; end if;
   if exists(select 1 from public.releases where request_id=req.id) then raise exception 'Action unavailable.' using detail='release_already_recorded'; end if;
   if req.completed_at is null or not clearance_private.all_steps_approved(req.id) then
     raise exception 'Action unavailable.' using detail='release_completion_invalid'; end if;
 elsif p_action='reject' then
   if actor.role<>'registrar' or req.status not in ('submitted','awaiting_final_confirmation') then raise exception 'Action unavailable.'; end if;
 else raise exception 'Action unavailable.';
 end if;
 if p_action in ('confirm','release') and exists(select 1 from public.request_holds where request_id=req.id and resolved_at is null) then raise exception 'Resolve every open hold first.' using detail='open_holds'; end if;
 if p_action='release' and delegated<>p_user then return delegated; end if;
 return null;
end;
$$;

create or replace function public.verify_qr(p_reference text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare req public.clearance_requests%rowtype; released public.releases%rowtype;
  approvers jsonb; valid boolean;
begin
  if coalesce(clearance_private.actor_role(),'') not in ('registrar','admin') and not public.can_release_clearances() then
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
    'released_at',released.released_at,'can_release',valid and released.request_id is null and public.can_release_clearances(),
    'qr_content',case when valid then req.reference_code else null end,
    'completed_comments',clearance_private.completed_comment_list(req.id));
end;
$$;

create or replace function public.release_clearance_request(p_request_id uuid,p_claimant_name text,p_id_checked boolean,p_note text default null,p_pin text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare stamp timestamptz;
begin
  if not public.can_release_clearances() then raise exception 'Action unavailable.'; end if;
  -- Locks request; the existing authority check also rejects duplicate release.
  perform clearance_private.approval_authority(auth.uid(),p_request_id,'release');
  if not clearance_private.all_steps_approved(p_request_id)
    or not exists(select 1 from public.clearance_requests where id=p_request_id and completed_at is not null)
    then raise exception 'Action unavailable.'; end if;
  if p_claimant_name is null or length(btrim(p_claimant_name)) not between 1 and 150
    or p_id_checked is null or length(p_note)>2000 then raise exception 'Enter valid claimant details.'; end if;
  if not clearance_private.check_approval_pin(p_request_id,'release',p_pin) then
    return jsonb_build_object('error','Invalid or expired PIN. Request a new PIN if needed.');
  end if;
  insert into public.releases(request_id,claimant_name,id_checked,note,released_by)
    values(p_request_id,btrim(p_claimant_name),p_id_checked,nullif(btrim(p_note),''),auth.uid()) returning released_at into stamp;
  insert into public.audit_log(request_id,actor_id,actor_role,action,remarks,occurred_at)
    values(p_request_id,auth.uid(),clearance_private.actor_role(),'released',nullif(btrim(p_note),''),stamp);
  return jsonb_build_object('request_id',p_request_id,'status','released','released_at',stamp);
end;
$$;

create or replace function clearance_private.snapshot_action() returns trigger
language plpgsql security definer set search_path='' as $$
declare actor public.profiles%rowtype; person public.profiles%rowtype; position text; represented uuid;
begin
 if tg_table_name='clearance_approvals' then
   if new.acted_by is null or new.acted_by is not distinct from old.acted_by and new.acted_at is not distinct from old.acted_at then return new; end if;
   select * into actor from public.profiles where id=new.acted_by;
   represented:=clearance_private.approval_authority(actor.id,new.request_id,case when new.status='rejected' then 'reject' else 'approve' end);
 else
   if new.actor_id is null then return new; end if;
   select * into actor from public.profiles where id=new.actor_id;
   if new.action='released' then
     represented:=clearance_private.release_registrar(actor.id);
     if represented=actor.id then represented:=null; end if;
   elsif new.action in ('approved','rejected') then
     select a.acted_for_profile_id into represented from public.clearance_approvals a
       where a.request_id=new.request_id and a.step_order=new.step_order and a.acted_by=actor.id;
   end if;
 end if;
 select name into position from public.positions where id=actor.position_id;
 if represented is not null then select * into person from public.profiles where id=represented; end if;
 if tg_table_name='clearance_approvals' then
   new.approver_name:=actor.full_name; new.approver_position:=coalesce(position,initcap(actor.role));
 else new.actor_name:=actor.full_name; new.actor_position:=coalesce(position,initcap(actor.role)); end if;
 new.acted_for_profile_id:=represented; new.acted_for_name:=person.full_name;
 select name into new.acted_for_position from public.positions where id=person.position_id;
 if represented is not null and person.role='registrar' then new.acted_for_position:='Registrar'; end if;
 return new;
end;
$$;

-- A release delegate can inspect the student's claim authorization attachment
-- through the existing short-lived signed-URL path, without general staff access.
create or replace function public.attachment_staff_path(p_attachment_id uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare item public.request_attachments%rowtype;
begin
  select * into item from public.request_attachments where id=p_attachment_id and state='ready';
  if not found then raise exception 'Attachment unavailable.'; end if;
  if not clearance_private.can_read_deficiencies(item.request_id) and not (
    public.can_release_clearances() and exists(
      select 1 from public.completed_comments c join public.clearance_requests r on r.id=c.request_id
      where c.attachment_path=item.file_path and r.status='completed'
    )) then raise exception 'Attachment unavailable.'; end if;
  insert into public.audit_log(request_id,actor_role,actor_id,action,attachment_id)
    values(item.request_id,clearance_private.actor_role(),auth.uid(),'attachment_viewed',item.id);
  return jsonb_build_object('id',item.id,'file_path',item.file_path);
end;
$$;

commit;
