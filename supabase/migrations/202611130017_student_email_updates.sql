-- Apply after migration 016, before deploying the updated notification workers.
-- Event snapshots keep delayed/retried emails independent of the current status.
begin;
alter table public.notification_log add column if not exists student_email jsonb;

create or replace function clearance_private.student_email_event(
  p_request uuid, p_action text, p_step integer
) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare reference text; role_name text; next_role text; ordinal integer; total integer;
begin
  select reference_code into reference from public.clearance_requests where id = p_request;
  select count(*) into total from public.clearance_approvals where request_id = p_request;
  if p_action = 'approved' then
    select position_name into role_name from public.clearance_approvals
      where request_id = p_request and step_order = p_step;
    select count(*) into ordinal from public.clearance_approvals
      where request_id = p_request and step_order <= p_step;
  end if;
  select position_name into next_role from public.clearance_approvals
    where request_id = p_request and (p_action = 'verified' or step_order > p_step)
    order by step_order limit 1;
  -- Explicit allowlist: never copy audit remarks, identities or contact details.
  return jsonb_build_object('action', p_action, 'reference', reference,
    'role', role_name, 'step', ordinal, 'total', total, 'next_role', next_role);
end;
$$;
revoke all on function clearance_private.student_email_event(uuid,text,integer)
  from public, anon, authenticated;

create or replace function clearance_private.queue_student_update()
returns trigger language plpgsql security definer set search_path = '' as $$
declare headline text; detail text;
begin
  if new.action = 'submitted' then
    -- Confirmation is email-only; preserve the existing push event set.
    insert into public.notification_log(request_id, channel, notification_type,
      recipient, deduplication_key, title, body)
    select new.request_id, 'email', 'request_status', email,
      'audit:' || new.id || ':email', 'Clearance request submitted', ''
    from public.clearance_requests where id = new.request_id
    on conflict (deduplication_key) do nothing;
  else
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
  end if;
  update public.notification_log
    set student_email = clearance_private.student_email_event(new.request_id, new.action, new.step_order)
    where deduplication_key = 'audit:' || new.id || ':email'
      and student_email is null;
  return new;
end;
$$;

-- Upgrade only unsent legacy emails, keeping their IDs and deduplication keys.
-- No historical submission confirmations are backfilled.
update public.notification_log n
set student_email = clearance_private.student_email_event(a.request_id, a.action, a.step_order)
from public.audit_log a
where n.deduplication_key = 'audit:' || a.id || ':email'
  and n.profile_id is null and n.channel = 'email'
  and n.status = 'queued' and n.student_email is null;
commit;
