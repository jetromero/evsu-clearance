-- Apply once after 023. Approval callers must handle {error: ...} responses.
begin;
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
insert into public.app_settings(key,value) values
 ('approval_pin_required','true'),('approval_pin_grace_minutes','0'),
 ('web_inactivity_minutes','30') on conflict(key) do nothing;
alter table public.app_settings add constraint approval_settings_valid check (
 (key<>'approval_pin_required' or jsonb_typeof(value)='boolean') and
 (key not in ('approval_pin_grace_minutes','web_inactivity_minutes') or
 (jsonb_typeof(value)='number' and value::text ~ '^[0-9]+$' and (value::text)::integer between 0 and 1440))
 and (key<>'web_inactivity_minutes' or (value::text)::integer>=1));

create table public.approval_pins (
 id uuid primary key default gen_random_uuid(),
 profile_id uuid not null references public.profiles(id),
 request_id uuid not null references public.clearance_requests(id),
 action text not null check(action in ('verify','approve','confirm','release')),
 code_hash text not null, expires_at timestamptz not null,
 attempts integer not null default 0 check(attempts between 0 and 5),
 used_at timestamptz, created_at timestamptz not null default clock_timestamp(),
 session_id text not null
);
create index approval_pin_binding on public.approval_pins(profile_id,request_id,action,created_at desc);
alter table public.approval_pins enable row level security;
revoke all on public.approval_pins from public,anon,authenticated,service_role;

create table public.position_delegations (
 id uuid primary key default gen_random_uuid(),
 profile_id uuid not null references public.profiles(id),
 delegate_id uuid not null references public.profiles(id),
 position_id uuid not null references public.positions(id),
 department_id uuid references public.departments(id),
 starts_at timestamptz not null, ends_at timestamptz not null,
 revoked_at timestamptz,
 check(profile_id<>delegate_id and ends_at>starts_at)
);
alter table public.position_delegations enable row level security;
revoke all on public.position_delegations from public,anon,authenticated,service_role;
grant select,insert,update on public.position_delegations to authenticated;
create policy delegations_admin on public.position_delegations for all to authenticated
 using(clearance_private.actor_role()='admin') with check(clearance_private.actor_role()='admin');
create policy delegations_own on public.position_delegations for select to authenticated
 using(clearance_private.actor_role()='staff' and auth.uid() in (profile_id,delegate_id));

create table public.request_releases (
 request_id uuid primary key references public.clearance_requests(id),
 claimant_name text not null check(length(btrim(claimant_name)) between 1 and 150),
 id_checked boolean not null, note text check(length(note)<=2000),
 released_by uuid not null references public.profiles(id),
 released_at timestamptz not null default clock_timestamp()
);
alter table public.request_releases enable row level security;
revoke all on public.request_releases from public,anon,authenticated,service_role;
grant select on public.request_releases to authenticated;
create policy releases_read on public.request_releases for select to authenticated
 using(clearance_private.actor_role() in ('admin','registrar'));

alter table public.clearance_approvals add column approver_name text,
 add column approver_position text,add column acted_for_profile_id uuid references public.profiles(id),
 add column acted_for_name text,add column acted_for_position text;
alter table public.audit_log add column actor_name text,add column actor_position text,
 add column acted_for_profile_id uuid references public.profiles(id),add column acted_for_name text,
 add column acted_for_position text;
alter table public.audit_log drop constraint audit_log_action_check;
alter table public.audit_log add constraint audit_log_action_check check(action in (
 'submitted','verified','approved','rejected','confirmed','resubmitted','released',
 'deficiency_added','deficiency_resolved','comment_added','attachment_uploaded',
 'attachment_removed','attachment_expired','attachment_abandoned','attachment_viewed'));

-- Returns the represented staff ID, or NULL when acting in one's own position.
-- Locking the directory rows and delegation keeps revocation/reassignment atomic.
create function clearance_private.approval_authority(p_user uuid,p_request uuid,p_action text)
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
   if actor.role not in ('admin','registrar') or req.status<>'completed' or exists(select 1 from public.request_releases where request_id=req.id) then raise exception 'Action unavailable.'; end if;
 elsif p_action='reject' then
   if actor.role<>'registrar' or req.status not in ('submitted','awaiting_final_confirmation') then raise exception 'Action unavailable.'; end if;
 else raise exception 'Action unavailable.';
 end if;
 if p_action in ('confirm','release') and exists(select 1 from public.request_holds where request_id=req.id and resolved_at is null) then raise exception 'Resolve every open hold first.'; end if;
 return null;
end;
$$;

-- Only the authenticated Edge Function can issue a code. Its user identity and
-- session ID come from an Auth-verified JWT, never from the request body.
create function public.issue_approval_pin(p_profile uuid,p_request uuid,p_action text,p_code text,p_session text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare stamp timestamptz; item uuid; email_address text;
begin
 if p_code is null or p_code !~ '^[0-9]{6}$' or coalesce(p_session,'')='' then raise exception 'Invalid PIN request.'; end if;
 perform pg_advisory_xact_lock(hashtextextended('approval-pin/'||p_profile,0));
 perform clearance_private.approval_authority(p_profile,p_request,p_action);
 stamp:=clock_timestamp();
 if exists(select 1 from public.approval_pins where profile_id=p_profile and created_at>stamp-interval '60 seconds') then return jsonb_build_object('error','Wait 60 seconds before requesting another PIN.'); end if;
 update public.approval_pins set expires_at=least(expires_at,stamp)
 where profile_id=p_profile and request_id=p_request and action=p_action and used_at is null;
 insert into public.approval_pins(profile_id,request_id,action,code_hash,expires_at,created_at,session_id)
 values(p_profile,p_request,p_action,extensions.crypt(p_code,extensions.gen_salt('bf',8)),stamp+interval '10 minutes',stamp,p_session) returning id into item;
 select email into email_address from public.profiles where id=p_profile;
 return jsonb_build_object('id',item,'email',email_address);
end;
$$;

create function clearance_private.check_approval_pin(p_request uuid,p_action text,p_pin text)
returns boolean language plpgsql security definer set search_path='' as $$
declare item public.approval_pins%rowtype; grace integer; required boolean; session text;
begin
 select (value::text)::boolean into required from public.app_settings where key='approval_pin_required';
 if not coalesce(required,true) then return true; end if;
 select (value::text)::integer into grace from public.app_settings where key='approval_pin_grace_minutes';
 session:=auth.jwt()->>'session_id';
 if coalesce(session,'')='' then return false; end if;
 if coalesce(grace,0)>0 and exists(select 1 from public.approval_pins where profile_id=auth.uid()
   and request_id=p_request and action=p_action and session_id=session
   and used_at>clock_timestamp()-make_interval(mins=>grace)) then return true; end if;
 select * into item from public.approval_pins where profile_id=auth.uid() and request_id=p_request
   and action=p_action and session_id=session order by created_at desc,id desc limit 1 for update;
 if not found or item.used_at is not null or item.expires_at<=clock_timestamp() or item.attempts>=5 then return false; end if;
 update public.approval_pins set attempts=attempts+1 where id=item.id;
 if p_pin is null or p_pin !~ '^[0-9]{6}$' or extensions.crypt(p_pin,item.code_hash)<>item.code_hash then return false; end if;
 update public.approval_pins set used_at=clock_timestamp() where id=item.id;
 return true;
end;
$$;

-- Snapshot only at the action time. Never backfill historical names by guessing
-- that today's directory is the same as the one at the original approval.
create function clearance_private.snapshot_action() returns trigger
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
   if new.action in ('approved','rejected') then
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
 return new;
end;
$$;
create trigger approval_snapshot before update on public.clearance_approvals for each row execute function clearance_private.snapshot_action();
create trigger audit_actor_snapshot before insert on public.audit_log for each row execute function clearance_private.snapshot_action();

create function public.get_web_inactivity_minutes() returns integer language sql stable security definer set search_path='' as $$
 select case when clearance_private.actor_role() is not null then coalesce((select (value::text)::integer from public.app_settings where key='web_inactivity_minutes'),30) else 30 end;
$$;

create or replace function clearance_private.execute_approval_action(p_request_id uuid, p_action text, p_remarks text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  req public.clearance_requests%rowtype;
  actor public.profiles%rowtype;
  next_step integer;
  final_status text;
  action_at timestamptz;
  action_remarks text := nullif(btrim(p_remarks), '');
begin
  select * into actor from public.profiles
  where id = (select auth.uid()) and is_active and not must_change_password for share;
  if not found or actor.role not in ('staff','registrar')
    or clearance_private.is_password_recovery_session() then
    raise exception 'An active signatory or Registrar account with a changed password is required.';
  end if;
  if p_action is null or p_action not in ('verify','approve','reject','confirm') then
    raise exception 'Unknown action.';
  end if;
  if length(action_remarks) > 2000 then raise exception 'Remarks must not exceed 2000 characters.'; end if;
  select * into req from public.clearance_requests where id = p_request_id for update;
  if not found  then
    raise exception 'Request unavailable.';
  end if;
  if req.status not in ('submitted','in_progress','awaiting_final_confirmation') then
    raise exception 'This request is not awaiting an action.';
  end if;
  -- Authorize the transition explicitly, independently of SELECT/RLS visibility.
  if actor.role = 'registrar' and p_action = 'reject'
    and req.status not in ('submitted', 'awaiting_final_confirmation') then
    raise exception 'The Registrar can reject only requests awaiting verification or final confirmation.';
  end if;
  if actor.role = 'staff' then
    if p_action not in ('approve', 'reject') or req.status <> 'in_progress'
      or req.registrar_verified_at is null or not exists (
        select 1 from public.clearance_approvals a
        where a.request_id = req.id and a.step_order = req.current_step_order
          and a.status = 'pending' 
      ) or exists (
        select 1 from public.clearance_approvals a where a.request_id = req.id
          and a.step_order < req.current_step_order and a.status <> 'approved'
      ) then
      raise exception 'This request is no longer pending for your position. Refresh the list.';
    end if;
  end if;
  -- Capture once AFTER the row lock. A transaction that waited for another
  -- decision must not record its earlier transaction-start time as this action.
  action_at := clock_timestamp();
  if p_action = 'verify' then
    if actor.role <> 'registrar' or req.status <> 'submitted' then
      raise exception 'Only the Registrar can verify a submitted request.';
    end if;
    if not exists (
      select 1 from public.clearance_approvals where request_id = req.id
        and step_order = req.current_step_order and status = 'not_reached'
    ) or exists (
      select 1 from public.clearance_approvals where request_id = req.id and status <> 'not_reached'
    ) then raise exception 'This request is not ready for verification. Refresh the list.'; end if;
    update public.clearance_requests set status = 'in_progress', registrar_verified_at = action_at,
      registrar_verified_by = actor.id, updated_at = action_at where id = req.id;
    update public.clearance_approvals set status = 'pending',
      became_actionable_at = coalesce(became_actionable_at, action_at)
      where request_id = req.id and step_order = req.current_step_order;
    insert into public.audit_log(request_id, actor_id, actor_role, action, remarks, occurred_at)
      values (req.id, actor.id, actor.role, 'verified', action_remarks, action_at);
  elsif p_action = 'approve' then
    if actor.role <> 'staff' or req.status <> 'in_progress' then
      raise exception 'Only the current signatory can approve this step.';
    end if;
    update public.clearance_approvals set status = 'approved', acted_by = actor.id,
      acted_at = action_at, remarks = action_remarks
      where request_id = req.id and step_order = req.current_step_order;
    select min(step_order) into next_step from public.clearance_approvals
      where request_id = req.id and step_order > req.current_step_order;
    update public.clearance_requests set current_step_order = next_step,
      status = case when next_step is null then 'awaiting_final_confirmation' else 'in_progress' end,
      updated_at = action_at where id = req.id;
    if next_step is not null then
      update public.clearance_approvals set status = 'pending',
        became_actionable_at = coalesce(became_actionable_at, action_at)
        where request_id = req.id and step_order = next_step;
    end if;
    insert into public.audit_log(request_id, actor_id, actor_role, action, step_order, remarks, occurred_at)
      values (req.id, actor.id, actor.role, 'approved', req.current_step_order, action_remarks, action_at);
  elsif p_action = 'confirm' then
    if actor.role <> 'registrar' or req.status <> 'awaiting_final_confirmation'
      or req.registrar_verified_at is null or req.current_step_order is not null
      or not exists (select 1 from public.clearance_approvals where request_id = req.id)
      or exists (
      select 1 from public.clearance_approvals where request_id = req.id and status <> 'approved'
    ) then raise exception 'Only the Registrar can confirm a request after every signatory has approved.'; end if;
    update public.clearance_requests set status = 'completed', completed_at = action_at,
      completed_by = actor.id, updated_at = action_at where id = req.id;
    insert into public.audit_log(request_id, actor_id, actor_role, action, remarks, occurred_at)
      values (req.id, actor.id, actor.role, 'confirmed', action_remarks, action_at);
  else
    if action_remarks is null then raise exception 'Rejection requires remarks.'; end if;
    -- Registrar rejects only at verification or final review.
    -- A staff member can only reach this branch for their own current pending step.
    if req.status = 'in_progress' then
      update public.clearance_approvals set status = 'rejected', acted_by = actor.id,
        acted_at = action_at, remarks = action_remarks
        where request_id = req.id and step_order = req.current_step_order;
    end if;
    update public.clearance_requests set status = 'rejected', rejection_stage = case req.status
      when 'submitted' then 'verification' when 'in_progress' then 'signatory'
      else 'final_confirmation' end, rejection_remarks = action_remarks, updated_at = action_at
      where id = req.id;
    insert into public.audit_log(request_id, actor_id, actor_role, action, step_order, remarks, occurred_at)
      values (req.id, actor.id, actor.role, 'rejected',
        case when req.status = 'in_progress' then req.current_step_order else null end, action_remarks, action_at);
  end if;
  select status into final_status from public.clearance_requests where id = req.id;
  return jsonb_build_object('request_id', req.id, 'status', final_status);
end;
$$;

-- Replace overloads rather than leaving an older PIN-free entry point.
drop function public.review_submitted_clearance_request(uuid,text,text);
drop function public.review_signatory_clearance_request(uuid,integer,text,text);
drop function public.confirm_clearance_completion(uuid);
drop function public.act_on_clearance_request(uuid,text,text);
create function public.act_on_clearance_request(p_request_id uuid,p_action text,p_remarks text default null,p_pin text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if clearance_private.actor_role() is null then raise exception 'Action unavailable.'; end if;
 perform clearance_private.approval_authority(auth.uid(),p_request_id,p_action);
 if p_action<>'reject' and not clearance_private.check_approval_pin(p_request_id,p_action,p_pin) then
   return jsonb_build_object('error','Invalid or expired PIN. Request a new PIN if needed.');
 end if;
 if p_action='release' then raise exception 'Use release_clearance_request.'; end if;
 return clearance_private.execute_approval_action(p_request_id,p_action,p_remarks);
end;
$$;
create function public.review_submitted_clearance_request(p_request_id uuid,p_action text,p_remarks text default null,p_pin text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if p_action is null or p_action not in ('verify','reject') then raise exception 'Choose Verify or Reject.'; end if;
 perform clearance_private.approval_authority(auth.uid(),p_request_id,p_action);
 perform 1 from public.clearance_requests where id=p_request_id and status='submitted' for update;
 if not found then raise exception 'Request status changed.'; end if;
 return public.act_on_clearance_request(p_request_id,p_action,p_remarks,p_pin);
end;
$$;
create function public.review_signatory_clearance_request(p_request_id uuid,p_step_order integer,p_action text,p_remarks text default null,p_pin text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if p_action is null or p_action not in ('approve','reject') then raise exception 'Choose Approve or Reject.'; end if;
 perform clearance_private.approval_authority(auth.uid(),p_request_id,p_action);
 perform 1 from public.clearance_requests where id=p_request_id and status='in_progress' and current_step_order=p_step_order for update;
 if not found then raise exception 'Request step changed.'; end if;
 return public.act_on_clearance_request(p_request_id,p_action,p_remarks,p_pin);
end;
$$;
create function public.confirm_clearance_completion(p_request_id uuid,p_pin text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
 result:=public.act_on_clearance_request(p_request_id,'confirm',null,p_pin);
 if result ? 'error' then return result; end if;
 return result || jsonb_build_object('completed_at',(select completed_at from public.clearance_requests where id=p_request_id));
end;
$$;
create function public.release_clearance_request(p_request_id uuid,p_claimant_name text,p_id_checked boolean,p_note text default null,p_pin text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if clearance_private.actor_role() not in ('admin','registrar') or clearance_private.actor_role() is null then raise exception 'Action unavailable.'; end if;
 perform clearance_private.approval_authority(auth.uid(),p_request_id,'release');
 if p_claimant_name is null or length(btrim(p_claimant_name)) not between 1 and 150 or p_id_checked is null or length(p_note)>2000 then raise exception 'Enter valid claimant details.'; end if;
 if not clearance_private.check_approval_pin(p_request_id,'release',p_pin) then return jsonb_build_object('error','Invalid or expired PIN. Request a new PIN if needed.'); end if;
 insert into public.request_releases(request_id,claimant_name,id_checked,note,released_by)
 values(p_request_id,btrim(p_claimant_name),p_id_checked,p_note,auth.uid());
 insert into public.audit_log(request_id,actor_id,actor_role,action,remarks)
 values(p_request_id,auth.uid(),clearance_private.actor_role(),'released',p_note);
 return jsonb_build_object('request_id',p_request_id,'status','released');
end;
$$;
revoke all on function public.issue_approval_pin(uuid,uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.issue_approval_pin(uuid,uuid,text,text,text) to service_role;
revoke all on function clearance_private.approval_authority(uuid,uuid,text),
 clearance_private.check_approval_pin(uuid,text,text),clearance_private.snapshot_action(),
 clearance_private.execute_approval_action(uuid,text,text),
 public.act_on_clearance_request(uuid,text,text,text) from public,anon,authenticated,service_role;
revoke all on function public.review_submitted_clearance_request(uuid,text,text,text),
 public.review_signatory_clearance_request(uuid,integer,text,text,text),public.confirm_clearance_completion(uuid,text),
 public.release_clearance_request(uuid,text,boolean,text,text),public.get_web_inactivity_minutes() from public,anon,authenticated,service_role;
grant execute on function public.review_submitted_clearance_request(uuid,text,text,text),
 public.review_signatory_clearance_request(uuid,integer,text,text,text),public.confirm_clearance_completion(uuid,text),
 public.release_clearance_request(uuid,text,boolean,text,text),public.get_web_inactivity_minutes() to authenticated;
notify pgrst,'reload schema';
commit;
