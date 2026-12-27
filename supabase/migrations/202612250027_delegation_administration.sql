-- Apply ONCE after 026. Preserves delegation IDs and immutable approval snapshots.
begin;
insert into public.app_settings(key,value) values
 ('approval_pin_required','true'),('approval_pin_grace_minutes','0'),
 ('show_approver_names_to_students','true'),('allow_self_delegation','false'),
 ('web_inactivity_minutes','30') on conflict(key) do nothing;
alter table public.app_settings add constraint self_delegation_boolean
 check(key<>'allow_self_delegation' or jsonb_typeof(value)='boolean');

alter table public.position_delegations rename to delegations;
alter table public.delegations rename column profile_id to delegator_profile_id;
alter table public.delegations rename column delegate_id to delegate_profile_id;
-- Existing rows predate creator tracking: leave unknown creators NULL.
alter table public.delegations add column created_by uuid references public.profiles(id),
 add column revoked_by uuid references public.profiles(id);
revoke all on public.delegations from public,anon,authenticated,service_role;
grant select on public.delegations to authenticated;
drop policy delegations_admin on public.delegations;
drop policy delegations_own on public.delegations;
create policy delegations_read on public.delegations for select to authenticated using(
 clearance_private.actor_role()='admin' or
 (clearance_private.actor_role()='staff' and auth.uid() in (delegator_profile_id,delegate_profile_id)));
-- Existing approval/PIN functions use this simple view, including row locks.
create view public.position_delegations with(security_invoker=true) as
 select id,delegator_profile_id as profile_id,delegate_profile_id as delegate_id,
 position_id,department_id,starts_at,ends_at,revoked_at from public.delegations;
revoke all on public.position_delegations from public,anon,authenticated,service_role;
grant select on public.position_delegations to authenticated;
create index delegation_active_recipient on public.delegations(delegate_profile_id,position_id,ends_at) where revoked_at is null;

create function public.create_delegation(p_position_id uuid,p_delegator_profile_id uuid,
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
 select * into office from public.positions where id=p_position_id and is_active for share;
 if not found then raise exception 'Choose an active position.'; end if;
 select * into owner from public.profiles where id=p_delegator_profile_id;
 select * into recipient from public.profiles where id=p_delegate_profile_id;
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

create function public.revoke_delegation(p_delegation_id uuid) returns void
language plpgsql security definer set search_path='' as $$
declare item public.delegations%rowtype; role text:=clearance_private.actor_role();
begin
 if role is null or role not in ('admin','staff') then raise exception 'Delegation unavailable.'; end if;
 perform pg_advisory_xact_lock(20261102,11);
 perform 1 from public.profiles where id=auth.uid() for share;
 if clearance_private.actor_role() is distinct from role then raise exception 'Delegation unavailable.'; end if;
 select * into item from public.delegations where id=p_delegation_id for update;
 if not found then raise exception 'Delegation unavailable.'; end if;
 if role<>'admin' and (item.delegator_profile_id<>auth.uid()
   or not coalesce((select value='true'::jsonb from public.app_settings where key='allow_self_delegation'),false)
   or not exists(select 1 from public.profiles where id=auth.uid() and position_id=item.position_id
      and (item.department_id is null or department_id=item.department_id)))
 then raise exception 'Delegation unavailable.'; end if;
 update public.delegations set revoked_at=clock_timestamp(),revoked_by=auth.uid() where id=item.id and revoked_at is null;
end;
$$;

-- Reassignment/deactivation must not silently revive an old delegation later.
create function clearance_private.revoke_departed_delegations() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if new.position_id is distinct from old.position_id or new.department_id is distinct from old.department_id
   or (old.is_active and not new.is_active) then
   update public.delegations set revoked_at=clock_timestamp(),revoked_by=auth.uid()
     where revoked_at is null and (delegator_profile_id=new.id or
       (delegate_profile_id=new.id and not new.is_active));
 end if;
 return new;
end;
$$;
create trigger revoke_departed_delegations after update on public.profiles
 for each row execute function clearance_private.revoke_departed_delegations();
revoke all on function clearance_private.revoke_departed_delegations() from public,anon,authenticated,service_role;

-- Used for queue/detail reads. Decision RPCs additionally lock and recheck these
-- conditions through approval_authority at PIN issuance AND action time.
create function clearance_private.has_step_authority(p_user uuid,p_position uuid,p_department uuid,p_scoped boolean)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.profiles p where p.id=p_user and p.role='staff'
 and p.is_active and not p.must_change_password and (
 (p.position_id=p_position and (not p_scoped or p.department_id=p_department)) or exists(
 select 1 from public.delegations d join public.profiles owner on owner.id=d.delegator_profile_id
 where d.delegate_profile_id=p.id and d.position_id=p_position and d.revoked_at is null
 and d.starts_at<=statement_timestamp() and d.ends_at>statement_timestamp()
 and owner.is_active and owner.role='staff' and owner.position_id=d.position_id
 and (not p_scoped or (d.department_id=p_department and owner.department_id=p_department)))));
$$;
create or replace function clearance_private.can_read_request(p_request_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profiles p
    join public.clearance_requests r on r.id = p_request_id
    where p.id = (select auth.uid()) and p.is_active and not p.must_change_password
      and not clearance_private.is_password_recovery_session()
      and (
        p.role in ('registrar', 'admin') or (
          p.role = 'staff' and r.status = 'in_progress'
          and r.registrar_verified_at is not null
          and not exists (
            select 1 from public.clearance_approvals earlier
            where earlier.request_id = r.id
              and earlier.step_order < r.current_step_order
              and earlier.status <> 'approved'
          )
          and exists (
            select 1 from public.clearance_approvals a
            where a.request_id = r.id and a.step_order = r.current_step_order
              and a.status = 'pending' and clearance_private.has_step_authority(p.id,a.position_id,r.department_id,a.is_department_scoped)
          )
        )
      )
  );
$$;

create or replace function clearance_private.can_read_deficiencies(p_request_id uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.clearance_requests where id=p_request_id) and (
 coalesce(clearance_private.actor_role() in ('admin','registrar'),false) or
 (coalesce(clearance_private.actor_role()='staff',false) and exists(select 1 from public.clearance_requests r
 join public.clearance_approvals a on a.request_id=r.id where r.id=p_request_id
 and clearance_private.has_step_authority(auth.uid(),a.position_id,r.department_id,a.is_department_scoped))));
$$;

-- Read-only metadata for an Acting for badge. Existing Pending queries already
-- pick up delegated rows through RLS; no public request-data view is introduced.
create function public.get_delegated_queue() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if clearance_private.actor_role() is distinct from 'staff' then raise exception 'Signatory access required.'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('request_id',r.id,'reference_code',r.reference_code,
 'student_name',r.student_name,'step_order',a.step_order,'position_name',a.position_name,
 'delegation_id',d.id,'acting_for_name',owner.full_name,'acting_for_position',a.position_name,
 'ends_at',d.ends_at) order by r.submitted_at,r.id),'[]'::jsonb) into result
 from public.clearance_requests r join public.clearance_approvals a on a.request_id=r.id and a.step_order=r.current_step_order
 join public.delegations d on d.position_id=a.position_id and d.delegate_profile_id=auth.uid()
 join public.profiles owner on owner.id=d.delegator_profile_id
 where clearance_private.can_read_request(r.id) and d.revoked_at is null
 and d.starts_at<=statement_timestamp() and d.ends_at>statement_timestamp()
 and owner.is_active and owner.role='staff' and owner.position_id=d.position_id
 and (not a.is_department_scoped or (d.department_id=r.department_id and owner.department_id=r.department_id))
 and not exists(select 1 from public.profiles p where p.id=auth.uid() and p.position_id=a.position_id
 and (not a.is_department_scoped or p.department_id=r.department_id));
 return result;
end;
$$;

create function public.get_inactive_staff_waiting_requests() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if clearance_private.actor_role() is distinct from 'admin' then raise exception 'Admin access required.'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('request_id',r.id,'reference_code',r.reference_code,
 'student_name',r.student_name,'position_id',a.position_id,'position_name',a.position_name,
 'department_id',r.department_id,'inactive_profile_id',p.id,'inactive_name',p.full_name,
 'waiting_since',a.became_actionable_at) order by a.became_actionable_at,r.id),'[]'::jsonb) into result
 from public.clearance_requests r join public.clearance_approvals a on a.request_id=r.id and a.step_order=r.current_step_order
 join public.profiles p on p.position_id=a.position_id and p.role='staff' and not p.is_active
 and (not a.is_department_scoped or p.department_id=r.department_id)
 where r.status='in_progress' and a.status='pending'
 and not exists(select 1 from public.clearance_approvals earlier where earlier.request_id=r.id and earlier.step_order<a.step_order and earlier.status<>'approved');
 return result;
end;
$$;

revoke all on function clearance_private.has_step_authority(uuid,uuid,uuid,boolean) from public,anon,authenticated,service_role;
revoke all on function public.create_delegation(uuid,uuid,uuid,timestamptz,timestamptz),
 public.revoke_delegation(uuid),public.get_delegated_queue(),public.get_inactive_staff_waiting_requests()
 from public,anon,authenticated,service_role;
grant execute on function public.create_delegation(uuid,uuid,uuid,timestamptz,timestamptz),
 public.revoke_delegation(uuid),public.get_delegated_queue(),public.get_inactive_staff_waiting_requests() to authenticated;
-- Existing reassign_position changes only the directory, never past decisions.
-- Existing PIN sender emails the Auth-verified ACTING profile, including delegates.
-- Expiry is enforced by starts_at <= server time < ends_at; no cron delay or
-- rewriting revoked_at is needed. Historical delegations remain available.
notify pgrst,'reload schema';
commit;
