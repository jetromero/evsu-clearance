-- Durable push + email outbox. Delivery never runs inside a login/approval.
begin;

alter table public.notification_log
  add column title text not null default 'EVSU Clearance',
  add column body text not null default '',
  add column available_at timestamptz not null default now(),
  add column lease_id uuid,
  add column lease_until timestamptz;
-- Delivery addresses and device tokens are server-only, including for Admin.
drop policy notifications_read on public.notification_log;
revoke all on public.notification_log from public, anon, authenticated;
grant all on public.notification_log to service_role;

create table public.staff_push_tokens (
  token text primary key check (length(token) between 1 and 4096),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  session_id uuid not null references auth.sessions(id) on delete cascade,
  updated_at timestamptz not null default now()
);
alter table public.staff_push_tokens enable row level security;
revoke all on public.staff_push_tokens from public, anon, authenticated;
grant all on public.staff_push_tokens to service_role;
create index staff_push_owner on public.staff_push_tokens(profile_id);

create function clearance_private.queue_notification(
  p_key text, p_kind text, p_title text, p_body text,
  p_profile uuid default null, p_request uuid default null
) returns void language plpgsql security definer set search_path = '' as $$
declare email_address text; device_token text;
begin
  if p_profile is not null then
    select email into email_address from public.profiles where id = p_profile and is_active;
  else
    select email, device_push_token into email_address, device_token
      from public.clearance_requests where id = p_request;
  end if;
  if email_address is null then return; end if;
  insert into public.notification_log(request_id, profile_id, channel, notification_type,
    recipient, deduplication_key, title, body)
  values (p_request, p_profile, 'email', p_kind, email_address, p_key || ':email', p_title, p_body)
  on conflict (deduplication_key) do nothing;
  if p_profile is not null then
    insert into public.notification_log(profile_id, channel, notification_type, recipient,
      deduplication_key, title, body)
    select p_profile, 'push', p_kind, token, p_key || ':push:' || md5(token), p_title, p_body
      from public.staff_push_tokens where profile_id = p_profile
    on conflict (deduplication_key) do nothing;
  elsif device_token is not null then
    insert into public.notification_log(request_id, channel, notification_type, recipient,
      deduplication_key, title, body)
    values (p_request, 'push', p_kind, device_token, p_key || ':push', p_title, p_body)
    on conflict (deduplication_key) do nothing;
  end if;
end;
$$;

-- A new Auth session is a real sign-in, unlike JWT refresh or app restoration.
-- Server capture also covers sign-ins outside this Flutter app.
create function clearance_private.queue_login_alert()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform clearance_private.queue_notification('login:' || new.id, 'login_alert',
    'New sign-in to EVSU Clearance',
    'Your staff account signed in on ' ||
    to_char(new.created_at at time zone 'Asia/Manila', 'Mon DD, YYYY HH24:MI') ||
    ' (Philippine time). If this was not you, reset your password and contact your Admin.',
    new.user_id);
  return new;
end;
$$;
create trigger clearance_login_alert after insert on auth.sessions
  for each row execute function clearance_private.queue_login_alert();

-- Audit events capture every approval, even when status remains in_progress.
create function clearance_private.queue_student_update()
returns trigger language plpgsql security definer set search_path = '' as $$
declare headline text; detail text;
begin
  if new.action = 'submitted' then return new; end if;
  headline := case new.action
    when 'confirmed' then 'Clearance completed'
    when 'rejected' then 'Clearance request rejected'
    else 'Clearance status updated' end;
  detail := case new.action
    when 'verified' then 'The Registrar verified your request.'
    when 'approved' then 'A signatory approved a step in your clearance.'
    when 'rejected' then 'Open Check Status to read the remarks and next steps.'
    when 'confirmed' then 'Your clearance is complete. Open Check Status to view your reference code and completion details.'
    when 'resubmitted' then 'Your request has been resubmitted for review.'
    else 'Open Check Status to view your progress.' end;
  -- No names, birthdates, rejection remarks or survey answers on lock screens.
  perform clearance_private.queue_notification('audit:' || new.id, 'request_status',
    headline, detail, null, new.request_id);
  return new;
end;
$$;
create trigger clearance_student_notification after insert on public.audit_log
  for each row execute function clearance_private.queue_student_update();

create function public.register_staff_push_token(p_token text, p_old_token text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare actor uuid := auth.uid(); session_key uuid;
begin
  if not exists (select 1 from public.profiles where id = actor and is_active)
    or clearance_private.is_password_recovery_session() then
    raise exception 'An active staff session is required.';
  end if;
  if p_token is null or length(p_token) not between 1 and 4096 then
    raise exception 'Invalid device token.';
  end if;
  session_key := nullif(auth.jwt()->>'session_id', '')::uuid;
  if not exists (select 1 from auth.sessions where id = session_key and user_id = actor) then
    raise exception 'An active staff session is required.';
  end if;
  delete from public.staff_push_tokens where token = p_old_token and profile_id = actor;
  insert into public.staff_push_tokens(token, profile_id, session_id) values (p_token, actor, session_key)
    on conflict (token) do update set profile_id = excluded.profile_id,
      session_id = excluded.session_id, updated_at = now();
  -- The first device registers AFTER Auth creates the session. Backfill only
  -- this session's push alert; the unique key prevents repeat registration spam.
  insert into public.notification_log(profile_id, channel, notification_type,
    recipient, deduplication_key, title, body)
  select actor, 'push', 'login_alert', p_token,
    'login:' || session_key || ':push:' || md5(p_token), n.title, n.body
  from public.notification_log n
  where n.deduplication_key = 'login:' || session_key || ':email'
    and n.profile_id = actor and n.created_at > now() - interval '10 minutes'
  on conflict (deduplication_key) do nothing;
end;
$$;

create function public.unregister_staff_push_token(p_token text)
returns void language sql security definer set search_path = '' as $$
  delete from public.staff_push_tokens where profile_id = auth.uid() and token = p_token;
$$;

-- No public table access: refresh a student's token only with their credentials.
create function public.update_student_push_token(p_student_id text, p_birthdate date, p_token text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_student_id is null or length(btrim(p_student_id)) not between 3 and 40
    or p_birthdate is null or p_token is null or length(p_token) not between 1 and 4096 then return; end if;
  if not clearance_private.allow_student_lookup(p_student_id) then return; end if;
  update public.clearance_requests set device_push_token = p_token
    where student_id = upper(btrim(p_student_id)) and birthdate = p_birthdate;
end;
$$;

create function public.has_pending_clearance(p_profile_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profiles p
    join public.clearance_approvals a on a.position_id = p.position_id and a.status = 'pending'
    join public.clearance_requests r on r.id = a.request_id and r.current_step_order = a.step_order
    where p.id = p_profile_id and p.role = 'staff' and p.is_active and not p.must_change_password
      and r.status = 'in_progress' and r.registrar_verified_at is not null
      and (not a.is_department_scoped or p.department_id = r.department_id)
      and not exists (select 1 from public.clearance_approvals earlier
        where earlier.request_id = r.id and earlier.step_order < a.step_order and earlier.status <> 'approved')
  );
$$;

create function clearance_private.queue_daily_reminders()
returns void language plpgsql security definer set search_path = '' as $$
declare person record;
begin
  for person in
    select p.id, count(*) as pending_count
    from public.profiles p
    join public.clearance_approvals a on a.position_id = p.position_id and a.status = 'pending'
    join public.clearance_requests r on r.id = a.request_id and r.current_step_order = a.step_order
    where p.role = 'staff' and p.is_active and not p.must_change_password
      and r.status = 'in_progress' and r.registrar_verified_at is not null
      and (not a.is_department_scoped or p.department_id = r.department_id)
      and not exists (select 1 from public.clearance_approvals earlier
        where earlier.request_id = r.id and earlier.step_order < a.step_order and earlier.status <> 'approved')
    group by p.id
  loop
    perform clearance_private.queue_notification(
      'daily:' || (now() at time zone 'Asia/Manila')::date || ':' || person.id,
      'pending_reminder', 'Pending clearance requests',
      'You have ' || person.pending_count || ' request(s) waiting for your review. Open your staff dashboard.', person.id);
  end loop;
end;
$$;

-- SKIP LOCKED + a lease protect overlapping cron calls; a crashed worker can retry.
create function public.claim_notifications(p_login_only boolean)
returns setof public.notification_log language plpgsql security definer set search_path = '' as $$
begin
  update public.notification_log set status = 'failed', last_error = 'retry_limit_reached',
    lease_id = null, lease_until = null
    where status = 'queued' and attempt_count >= 6 and lease_until < now();
  update public.notification_log set status = 'failed', last_error = 'reminder_expired',
    lease_id = null, lease_until = null
    where status = 'queued' and notification_type = 'pending_reminder'
      and (created_at at time zone 'Asia/Manila')::date < (now() at time zone 'Asia/Manila')::date
      and (lease_until is null or lease_until < now());
  return query
  with picked as (
    select id from public.notification_log
    where status = 'queued' and available_at <= now() and attempt_count < 6
      and (lease_until is null or lease_until < now())
      and ((notification_type = 'login_alert') = p_login_only)
    order by created_at limit 10 for update skip locked
  )
  update public.notification_log n set lease_id = gen_random_uuid(),
    lease_until = now() + interval '5 minutes', attempt_count = attempt_count + 1
  from picked where n.id = picked.id returning n.*;
end;
$$;

create function public.finish_notification(p_id uuid, p_lease uuid, p_outcome text, p_error text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_outcome not in ('sent', 'retry', 'failed') then raise exception 'Invalid outcome'; end if;
  update public.notification_log set
    status = case when p_outcome = 'sent' then 'sent'
      when p_outcome = 'failed' or attempt_count >= 6 then 'failed' else 'queued' end,
    sent_at = case when p_outcome = 'sent' then now() else null end,
    last_error = left(p_error, 120), lease_until = null, lease_id = null,
    available_at = now() + make_interval(secs => (30 * power(2, attempt_count))::integer)
  where id = p_id and lease_id = p_lease;
end;
$$;

revoke all on function clearance_private.queue_notification(text,text,text,text,uuid,uuid),
  clearance_private.queue_login_alert(), clearance_private.queue_student_update(),
  clearance_private.queue_daily_reminders() from public, anon, authenticated;
revoke all on function public.register_staff_push_token(text,text), public.unregister_staff_push_token(text),
  public.update_student_push_token(text,date,text), public.claim_notifications(boolean),
  public.finish_notification(uuid,uuid,text,text), public.has_pending_clearance(uuid) from public, anon, authenticated;
grant execute on function public.register_staff_push_token(text,text), public.unregister_staff_push_token(text) to authenticated;
grant execute on function public.update_student_push_token(text,date,text) to anon, authenticated;
grant execute on function public.claim_notifications(boolean), public.finish_notification(uuid,uuid,text,text),
  public.has_pending_clearance(uuid) to service_role;

commit;
