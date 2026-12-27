-- Apply after 032. Diagnostics contain reason codes, never student data/secrets.
begin;
create table public.student_service_diagnostics (
  minute timestamptz not null,
  action text not null check(action in ('send','verify','submit','lookup','recover')),
  stage text not null check(length(stage) between 1 and 80 and stage ~ '^[a-z_]+$'),
  reason text not null check(length(reason) between 1 and 100 and reason ~ '^[A-Za-z0-9_]+$'),
  occurrences bigint not null default 1,
  last_seen timestamptz not null default clock_timestamp(),
  primary key(minute,action,stage,reason)
);
alter table public.student_service_diagnostics enable row level security;
revoke all on public.student_service_diagnostics from public,anon,authenticated,service_role;
grant select on public.student_service_diagnostics to authenticated;
create policy diagnostics_admin_read on public.student_service_diagnostics for select to authenticated
  using(clearance_private.actor_role()='admin');
create function public.record_student_service_failure(p_action text,p_stage text,p_reason text)
returns void language sql security definer set search_path='' as $$
  insert into public.student_service_diagnostics(minute,action,stage,reason)
    values(date_trunc('minute',clock_timestamp()),p_action,p_stage,p_reason)
  on conflict(minute,action,stage,reason) do update set
    occurrences=public.student_service_diagnostics.occurrences+1,last_seen=clock_timestamp();
$$;
revoke all on function public.record_student_service_failure(text,text,text) from public,anon,authenticated;
grant execute on function public.record_student_service_failure(text,text,text) to service_role;
select cron.schedule('student-service-diagnostics-retention','37 3 * * *',
  $job$delete from public.student_service_diagnostics where minute<now()-interval '14 days'$job$);
notify pgrst,'reload schema';
commit;
