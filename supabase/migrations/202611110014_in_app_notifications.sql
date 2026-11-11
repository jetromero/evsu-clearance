-- Apply AFTER migrations 001-013. Paste this entire file into Supabase SQL Editor
-- and Run as postgres. Safe to rerun; it does not backfill old notifications.
-- Push/email delivery still uses the existing workers and their configured cron.
begin;

create extension if not exists pg_cron;

create table if not exists public.in_app_notifications (
  id uuid primary key default gen_random_uuid(),
  recipient_profile_id uuid not null references public.profiles(id) on delete cascade,
  type text not null check (type in (
    'new_request', 'ready_for_confirmation', 'request_resubmitted',
    'step_reached', 'overdue_reminder'
  )),
  title text not null check (length(title) between 1 and 120),
  body text not null check (length(body) between 1 and 500),
  request_id uuid references public.clearance_requests(id) on delete cascade,
  created_at timestamptz not null default now(),
  read_at timestamptz,
  -- One bell item per event/recipient, regardless of the number of devices.
  event_key text not null,
  unique (recipient_profile_id, event_key),
  check (read_at is null or read_at >= created_at)
);
create index if not exists in_app_notifications_inbox
  on public.in_app_notifications(recipient_profile_id, created_at desc, id);
create index if not exists in_app_notifications_unread
  on public.in_app_notifications(recipient_profile_id) where read_at is null;
create index if not exists in_app_notifications_retention
  on public.in_app_notifications(created_at);

alter table public.in_app_notifications enable row level security;
revoke all on public.in_app_notifications from public, anon, authenticated;
grant select on public.in_app_notifications to authenticated;
-- RLS alone would also allow changing the message/recipient. Grant only read_at.
grant update(read_at) on public.in_app_notifications to authenticated;
grant all on public.in_app_notifications to service_role;

drop policy if exists in_app_notifications_read_own on public.in_app_notifications;
create policy in_app_notifications_read_own on public.in_app_notifications
  for select to authenticated using (
    recipient_profile_id = (select auth.uid())
    and (select clearance_private.actor_role()) in ('staff', 'registrar', 'admin')
  );
drop policy if exists in_app_notifications_mark_own_read on public.in_app_notifications;
create policy in_app_notifications_mark_own_read on public.in_app_notifications
  for update to authenticated using (
    recipient_profile_id = (select auth.uid())
    and (select clearance_private.actor_role()) in ('staff', 'registrar', 'admin')
  ) with check (
    recipient_profile_id = (select auth.uid())
    and (select clearance_private.actor_role()) in ('staff', 'registrar', 'admin')
  );

-- Store the server's first read time, including for a bulk "Mark all as read".
create or replace function clearance_private.set_notification_read_at()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.read_at is null then
    raise exception 'Notifications can only be marked read.';
  end if;
  new.read_at := coalesce(old.read_at, clock_timestamp());
  return new;
end;
$$;
drop trigger if exists in_app_notification_read_at on public.in_app_notifications;
create trigger in_app_notification_read_at before update of read_at
  on public.in_app_notifications for each row
  execute function clearance_private.set_notification_read_at();

-- A single internal entry point writes the bell item AND the existing outbox.
-- Message text is an allowlist of fixed templates, never student data/remarks.
create or replace function clearance_private.notify_staff_in_app(
  p_event_key text, p_type text, p_recipient uuid, p_request uuid default null
) returns void language plpgsql security definer set search_path = '' as $$
declare headline text; detail text; recipient_role text; inserted_id uuid;
begin
  select role into recipient_role from public.profiles
    where id = p_recipient and is_active and not must_change_password;
  if recipient_role is null then return; end if;
  case p_type
    when 'new_request' then
      headline := 'New clearance request';
      detail := 'A new clearance request is waiting for Registrar verification.';
    when 'ready_for_confirmation' then
      headline := 'Ready for final confirmation';
      detail := 'All signatories have approved a clearance request. Open Confirm to review it.';
    when 'request_resubmitted' then
      headline := 'Clearance request resubmitted';
      detail := 'A student resubmitted a clearance request. Open the request to review its current stage.';
    when 'step_reached' then
      headline := 'Clearance request ready for review';
      detail := 'A clearance request has reached your position. Open Pending to review it.';
    when 'overdue_reminder' then
      headline := 'Overdue clearance reminder';
      detail := 'You have clearance requests waiting at least five days for your review. Open Pending.';
    else raise exception 'Unknown in-app notification type.';
  end case;
  if (p_type in ('new_request', 'ready_for_confirmation', 'request_resubmitted')
      and recipient_role <> 'registrar')
    or (p_type in ('step_reached', 'overdue_reminder') and recipient_role <> 'staff') then
    return;
  end if;
  insert into public.in_app_notifications
    (recipient_profile_id, type, title, body, request_id, event_key)
  values (p_recipient, p_type, headline, detail, p_request, p_event_key)
  on conflict (recipient_profile_id, event_key) do nothing
  returning id into inserted_id;
  if inserted_id is null then return; end if;
  perform clearance_private.queue_notification(
    p_event_key || ':' || p_recipient,
    case when p_type = 'overdue_reminder' then 'pending_reminder' else 'request_status' end,
    headline, detail, p_recipient, p_request
  );
end;
$$;

-- Workflow RPCs already append an audit event AFTER saving the new stage.
-- Listen there, alongside clearance_student_notification, so resubmission and
-- approvals within in_progress are covered without changing the workflow RPCs.
create or replace function clearance_private.queue_staff_workflow_notifications()
returns trigger language plpgsql security definer set search_path = '' as $$
declare req public.clearance_requests%rowtype; person record; registrar_type text;
begin
  if new.action not in ('submitted', 'verified', 'approved', 'resubmitted') then return new; end if;
  select * into req from public.clearance_requests where id = new.request_id;
  if not found then return new; end if;
  registrar_type := case
    when new.action = 'submitted' and req.status = 'submitted' then 'new_request'
    when new.action = 'resubmitted' then 'request_resubmitted'
    when new.action = 'approved' and req.status = 'awaiting_final_confirmation'
      and not exists (select 1 from public.clearance_approvals
                      where request_id = req.id and status <> 'approved')
      then 'ready_for_confirmation'
    else null end;
  if registrar_type is not null then
    for person in select id from public.profiles
      where role = 'registrar' and is_active and not must_change_password
    loop
      perform clearance_private.notify_staff_in_app(
        'staff-audit:' || new.id, registrar_type, person.id, req.id);
    end loop;
  end if;
  if new.action in ('verified', 'approved', 'resubmitted')
    and req.status = 'in_progress' and req.registrar_verified_at is not null then
    for person in
      select p.id from public.profiles p
      join public.clearance_approvals a on a.position_id = p.position_id
      where a.request_id = req.id and a.step_order = req.current_step_order
        and a.status = 'pending' and p.role = 'staff'
        and p.is_active and not p.must_change_password
        and (not a.is_department_scoped or p.department_id = req.department_id)
        and not exists (select 1 from public.clearance_approvals earlier
          where earlier.request_id = req.id and earlier.step_order < a.step_order
            and earlier.status <> 'approved')
    loop
      perform clearance_private.notify_staff_in_app(
        'staff-audit:' || new.id, 'step_reached', person.id, req.id);
    end loop;
  end if;
  return new;
end;
$$;
drop trigger if exists clearance_staff_notification on public.audit_log;
create trigger clearance_staff_notification after insert on public.audit_log
  for each row execute function clearance_private.queue_staff_workflow_notifications();

-- Keep the existing daily pending reminders. If the recipient has overdue work,
-- the same daily event now also creates ONE bell item (opens the Pending tab).
-- Five full days / 120 hours matches pending_queue.dart, including weekends.
create or replace function clearance_private.queue_daily_reminders()
returns void language plpgsql security definer set search_path = '' as $$
declare person record; daily_key text;
begin
  for person in
    select p.id, count(*) as pending_count,
      count(*) filter (where a.became_actionable_at <= now() - interval '120 hours') as overdue_count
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
    daily_key := 'daily:' || (now() at time zone 'Asia/Manila')::date;
    if person.overdue_count > 0 then
      perform clearance_private.notify_staff_in_app(daily_key, 'overdue_reminder', person.id);
    else
      perform clearance_private.queue_notification(
        daily_key || ':' || person.id, 'pending_reminder', 'Pending clearance requests',
        'You have ' || person.pending_count || ' request(s) waiting for your review. Open your staff dashboard.', person.id);
    end if;
  end loop;
end;
$$;

create or replace function clearance_private.cleanup_in_app_notifications()
returns void language sql security definer set search_path = '' as $$
  delete from public.in_app_notifications where created_at < now() - interval '90 days';
$$;

-- Internal writers/maintenance must never be callable by mobile clients.
revoke all on function clearance_private.set_notification_read_at(),
  clearance_private.notify_staff_in_app(text,text,uuid,uuid),
  clearance_private.queue_staff_workflow_notifications(),
  clearance_private.queue_daily_reminders(),
  clearance_private.cleanup_in_app_notifications() from public, anon, authenticated;

-- Primary-key replica identity is sufficient for INSERT/UPDATE notifications.
-- Subscribe to those events; DELETE events do not have row-level authorization.
do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
  if not exists (select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'in_app_notifications') then
    alter publication supabase_realtime add table public.in_app_notifications;
  end if;
end;
$$;

-- Keep a previously configured daily reminder schedule; install it if absent.
-- Supabase cron uses UTC: 00:00 UTC = 08:00 in the Philippines.
do $$
begin
  if not exists (select 1 from cron.job where jobname = 'clearance-daily-reminders') then
    perform cron.schedule('clearance-daily-reminders', '0 0 * * *',
      'select clearance_private.queue_daily_reminders();');
  end if;
end;
$$;
-- A named schedule is updated on rerun rather than duplicated.
-- 18:00 UTC = 02:00 the following day in the Philippines.
select cron.schedule('clearance-in-app-cleanup', '0 18 * * *',
  'select clearance_private.cleanup_in_app_notifications();');

commit;
