-- Apply after 028, before deploying the student functions in this release.
begin;

-- A separate, committed RPC spends the budget BEFORE the Edge Function parses
-- JSON or validates tokens. Invalid input cannot roll back its own rate limit.
-- Existing OTP/email, failed-reference and attachment limits remain in force.
create function public.student_endpoint_rate_limit(p_action text, p_ip_hash text)
returns boolean language plpgsql security definer set search_path='' as $$
declare quota integer; stamp timestamptz;
begin
  quota := case p_action
    when 'send' then 30 when 'verify' then 60 when 'submit' then 20
    when 'recover' then 10 when 'lookup' then 60 else null end;
  if quota is null or p_ip_hash is null or p_ip_hash !~ '^[0-9a-f]{64}$' then
    return false;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('student-edge/'||p_action||'/'||p_ip_hash,0));
  stamp := clock_timestamp();
  if (select count(*) from clearance_private.student_access_events
      where kind='edge:'||p_action and ip_hash=p_ip_hash
        and created_at>stamp-interval '15 minutes') >= quota then
    return false;
  end if;
  insert into clearance_private.student_access_events(kind,ip_hash,created_at)
    values('edge:'||p_action,p_ip_hash,stamp);
  return true;
end;
$$;
revoke all on function public.student_endpoint_rate_limit(text,text) from public,anon,authenticated;
grant execute on function public.student_endpoint_rate_limit(text,text) to service_role;
-- Keep only one day of hashed-IP events; all limit windows are at most one hour.
-- This table already has RLS and denies all client access.
select cron.schedule('student-access-retention','17 * * * *',
  $job$delete from clearance_private.student_access_events
    where created_at < clock_timestamp()-interval '1 day'$job$);
notify pgrst,'reload schema';
commit;
