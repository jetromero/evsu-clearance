-- Run AFTER migration 010, deployment, and the two Vault secrets in the guide.
-- Rerunnable. Supabase's cron schedule uses UTC; 00:00 UTC = 8 AM Philippines.
create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;

create or replace function clearance_private.invoke_notification_worker(p_function text)
returns void language plpgsql security definer set search_path = '' as $$
declare project_url text; worker_secret text;
begin
  if p_function not in ('login-alert', 'send-notifications') then raise exception 'Unknown worker'; end if;
  select decrypted_secret into project_url from vault.decrypted_secrets where name = 'notification_project_url';
  select decrypted_secret into worker_secret from vault.decrypted_secrets where name = 'notification_worker_secret';
  if project_url is null or worker_secret is null then raise exception 'Notification Vault secrets are missing'; end if;
  perform net.http_post(url := rtrim(project_url, '/') || '/functions/v1/' || p_function,
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || worker_secret),
    body := '{}'::jsonb, timeout_milliseconds := 120000);
end;
$$;
revoke all on function clearance_private.invoke_notification_worker(text) from public, anon, authenticated;

select cron.schedule('clearance-login-alerts', '* * * * *',
  $$select clearance_private.invoke_notification_worker('login-alert');$$);
select cron.schedule('clearance-notification-delivery', '* * * * *',
  $$select clearance_private.invoke_notification_worker('send-notifications');$$);
select cron.schedule('clearance-daily-reminders', '0 0 * * *',
  $$select clearance_private.queue_daily_reminders();$$);
