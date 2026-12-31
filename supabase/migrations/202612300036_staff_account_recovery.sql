-- Apply after 035, before deploying the matching Edge Functions.
begin;

create table public.staff_account_diagnostics (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default clock_timestamp(),
  operation text not null check (length(operation) <= 80),
  stage text not null check (length(stage) <= 80),
  error_code text not null check (length(error_code) <= 100),
  exception_type text not null check (length(exception_type) <= 100),
  http_status integer
);
alter table public.staff_account_diagnostics enable row level security;
revoke all on public.staff_account_diagnostics from public, anon, authenticated;
grant select on public.staff_account_diagnostics to authenticated;
grant insert on public.staff_account_diagnostics to service_role;
grant usage on sequence public.staff_account_diagnostics_id_seq to service_role;
create policy staff_diagnostics_admin on public.staff_account_diagnostics
  for select to authenticated using (clearance_private.actor_role() = 'admin');

-- Reuse the private, hashed, short-lived rate-limit event store. Supabase Auth
-- also enforces its own OTP expiry, single use, resend and verification limits.
create function public.staff_recovery_rate_limit(p_kind text, p_key text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare quota integer; stamp timestamptz := clock_timestamp();
begin
  quota := case p_kind when 'ip' then 30 when 'send' then 3 when 'code' then 5 end;
  if quota is null or p_key is null or p_key !~ '^[0-9a-f]{64}$' then return false; end if;
  perform pg_advisory_xact_lock(hashtextextended('staff-recovery/'||p_kind||p_key,0));
  if (select count(*) from clearance_private.student_access_events
      where kind='staff:'||p_kind and ip_hash=p_key
      and created_at>stamp-interval '15 minutes') >= quota then return false; end if;
  if p_kind='send' and exists(select 1 from clearance_private.student_access_events
      where kind='staff:send' and ip_hash=p_key
      and created_at>stamp-interval '60 seconds') then return false; end if;
  insert into clearance_private.student_access_events(kind,ip_hash,created_at)
    values('staff:'||p_kind,p_key,stamp);
  return true;
end;
$$;
revoke all on function public.staff_recovery_rate_limit(text,text) from public,anon,authenticated;
grant execute on function public.staff_recovery_rate_limit(text,text) to service_role;

alter table public.profiles add column sessions_revoked_at timestamptz;
revoke update(email) on public.profiles from authenticated;

-- Service-only operations authorize ONE Auth update, with a short expiry and
-- the verified Admin identity. Auth + profiles are committed by the same trigger.
create table clearance_private.staff_email_changes (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid not null references public.profiles(id),
  profile_id uuid not null references public.profiles(id),
  old_email text not null,
  new_email text not null,
  created_at timestamptz not null default clock_timestamp(),
  applied_at timestamptz
);
alter table clearance_private.staff_email_changes enable row level security;
revoke all on clearance_private.staff_email_changes from public,anon,authenticated;

create function public.prepare_staff_email_change(p_actor uuid, p_profile uuid, p_email text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare target public.profiles%rowtype; current_email text; change_id uuid; normalized text := lower(btrim(p_email));
begin
  perform 1 from public.profiles where id=p_actor and role='admin'
    and is_active and not must_change_password for share;
  if not found or p_actor=p_profile then raise exception 'Admin required.' using errcode='42501'; end if;
  -- Lock Auth first, matching its update/trigger lock order.
  select email into current_email from auth.users where id=p_profile for update;
  select * into target from public.profiles where id=p_profile for update;
  if current_email is null or target.role not in ('staff','registrar') or target.id is null then
    raise exception 'Staff account missing.' using errcode='P0002';
  end if;
  if normalized is null or length(normalized)>254 or
    normalized !~ '^[^[:space:]<>@,;]+@[^[:space:]<>@,;]+\.[^[:space:]<>@,;]+$' then
    raise exception 'Invalid email.' using errcode='22023';
  end if;
  if not exists(select 1 from public.app_settings where key='allowed_staff_email_domains'
      and value ? split_part(normalized,'@',2)) then
    raise exception 'Email domain is not allowed.' using errcode='22023';
  end if;
  if lower(current_email)=normalized then
    raise exception 'Email is unchanged.' using errcode='22023';
  end if;
  if exists(select 1 from auth.users where lower(email)=normalized and id<>p_profile)
    or exists(select 1 from public.profiles where lower(email)=normalized and id<>p_profile) then
    raise exception 'Email already registered.' using errcode='23505';
  end if;
  insert into clearance_private.staff_email_changes(actor_id,profile_id,old_email,new_email)
    values(p_actor,p_profile,current_email,normalized) returning id into change_id;
  -- GoTrue writes email BEFORE app_metadata during updateUserById. Store this
  -- service-owned authorization now; passing metadata in that API call is too late.
  update auth.users set raw_app_meta_data=coalesce(raw_app_meta_data,'{}'::jsonb)
    || jsonb_build_object('staff_email_change_id',change_id) where id=p_profile;
  return jsonb_build_object('id',change_id,'email',normalized);
end;
$$;
revoke all on function public.prepare_staff_email_change(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.prepare_staff_email_change(uuid,uuid,text) to service_role;

-- Deleting refresh sessions alone does not invalidate an already-issued JWT.
-- After an email change, authorize only sessions created after that change.
create function public.staff_session_is_current(p_user uuid,p_session text)
returns boolean language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.profiles p where p.id=p_user and (
    p.sessions_revoked_at is null or exists(select 1 from auth.sessions s
      where s.user_id=p.id and s.id::text=p_session and s.created_at>p.sessions_revoked_at)));
$$;
revoke all on function public.staff_session_is_current(uuid,text) from public,anon,authenticated;
grant execute on function public.staff_session_is_current(uuid,text) to service_role;

create function clearance_private.staff_session_current()
returns boolean language sql stable security definer set search_path='' as $$
  select public.staff_session_is_current(auth.uid(),auth.jwt()->>'session_id');
$$;
revoke all on function clearance_private.staff_session_current() from public,anon;
grant execute on function clearance_private.staff_session_current() to authenticated;

-- Existing privileged workflows all check this recovery gate (directly or
-- through actor_role). Reject revoked sessions before checking their AMR.
create or replace function clearance_private.is_password_recovery_session()
returns boolean language plpgsql stable security definer set search_path='' as $$
begin
  if auth.uid() is not null and not clearance_private.staff_session_current() then
    raise exception 'Please sign in again.' using errcode='42501';
  end if;
  return exists(select 1 from jsonb_array_elements(
    case when jsonb_typeof(auth.jwt()->'amr')='array' then auth.jwt()->'amr' else '[]'::jsonb end
  ) entry where entry->>'method' in ('recovery','invite') or entry #>> '{}' in ('recovery','invite'));
end;
$$;

-- Cover direct table reads/writes as well as privileged RPCs, including own-row
-- profile/notification policies. Keep anonymous student policies unchanged.
do $$ declare tab record; begin
  for tab in select schemaname,tablename from pg_tables
      where schemaname='public' and rowsecurity loop
    execute format('create policy current_staff_session on %I.%I as restrictive for all to authenticated using ((select clearance_private.staff_session_current())) with check ((select clearance_private.staff_session_current()))',tab.schemaname,tab.tablename);
  end loop;
end $$;
create policy current_staff_session on storage.objects as restrictive for all to authenticated
  using ((select clearance_private.staff_session_current()))
  with check ((select clearance_private.staff_session_current()));

-- Extend the existing durable email outbox without changing push behavior.
-- Preserve every currently allowed notification kind in the deployed schema.
do $$ declare definition text; begin
  select pg_get_constraintdef(oid) into definition from pg_constraint
    where conrelid='public.notification_log'::regclass and conname='notification_log_notification_type_check';
  if definition is null then raise exception 'Notification type constraint missing.'; end if;
  alter table public.notification_log drop constraint notification_log_notification_type_check;
  execute 'alter table public.notification_log add constraint notification_log_notification_type_check CHECK (notification_type = ''staff_email_changed'' OR ' || substring(definition from 7) || ')';
end $$;

create function clearance_private.apply_staff_email_change()
returns trigger language plpgsql security definer set search_path='' as $$
declare item clearance_private.staff_email_changes%rowtype; stamp timestamptz:=clock_timestamp();
begin
  if not exists(select 1 from public.profiles where id=new.id) then return new; end if;
  -- Staff cannot start an Auth self-service email change, even via direct API.
  if coalesce(new.email_change,'')<>coalesce(old.email_change,'') and coalesce(new.email_change,'')<>'' then
    raise exception 'Ask your Admin to change your email.' using errcode='42501';
  end if;
  if new.email is not distinct from old.email then return new; end if;
  select * into item from clearance_private.staff_email_changes
    where id::text=new.raw_app_meta_data->>'staff_email_change_id'
      and profile_id=new.id and old_email=old.email and new_email=new.email
      and applied_at is null and created_at>stamp-interval '10 minutes' for update;
  if item.id is null or not exists(select 1 from public.profiles where id=item.actor_id
      and role='admin' and is_active and not must_change_password) then
    raise exception 'Authorized email change required.' using errcode='42501';
  end if;
  if not exists(select 1 from public.app_settings where key='allowed_staff_email_domains'
      and value ? split_part(new.email,'@',2)) then
    raise exception 'Email domain is not allowed.' using errcode='22023';
  end if;
  update public.profiles set email=new.email,sessions_revoked_at=stamp where id=new.id;
  -- A trigger error rolls back the Auth email, profile, audit and outbox together.
  insert into public.setup_audit_log(actor_id,actor_name,table_name,operation,before_value,after_value)
    values(item.actor_id,(select full_name from public.profiles where id=item.actor_id),
      'profiles','CHANGE_EMAIL',jsonb_build_object('id',new.id,'email',old.email),
      jsonb_build_object('id',new.id,'email',new.email));
  insert into public.notification_log(profile_id,channel,notification_type,recipient,deduplication_key,title,body)
    values(new.id,'email','staff_email_changed',old.email,'staff-email-change:'||item.id,
      'Your EVSU Clearance account email was changed',
      'An Admin changed the email address for your EVSU Clearance staff account. Sign in again using your new email address. If you did not expect this change, contact your school Admin immediately.');
  delete from auth.sessions where user_id=new.id;
  new.recovery_token:='';
  new.confirmation_token:='';
  new.email_change_token_new:='';
  new.email_change_token_current:='';
  new.email_change:='';
  update clearance_private.staff_email_changes set applied_at=stamp where id=item.id;
  return new;
end;
$$;
revoke all on function clearance_private.apply_staff_email_change() from public,anon,authenticated,service_role;
create trigger clearance_staff_email_change before update of email,email_change on auth.users
  for each row execute function clearance_private.apply_staff_email_change();

select cron.schedule('staff-account-diagnostics-retention','41 2 * * *',
  $job$delete from public.staff_account_diagnostics where created_at<clock_timestamp()-interval '90 days';
    delete from clearance_private.staff_email_changes where created_at<clock_timestamp()-interval '90 days';$job$);
notify pgrst,'reload schema';
commit;
