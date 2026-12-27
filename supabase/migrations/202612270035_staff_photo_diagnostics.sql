-- Staff-reported technical failures. These reports are not authority/audit events.
-- No photo names, signed URLs, emails, tokens or raw exception text are accepted.
begin;
create table public.staff_photo_diagnostics (
  id bigint generated always as identity primary key,
  occurred_at timestamptz not null default clock_timestamp(),
  actor_id uuid not null,
  stage text not null check (stage in ('pick','read_bytes','resize','crop','encode',
    'upload','save_path','signed_url','image_load','profile_refresh','remove')),
  exception_type text not null check (exception_type in
    ('exception','storage','database','platform','image_load')),
  reason text not null check (reason in ('local_blob_read_failed','bucket_missing',
    'storage_policy_denied','session_rejected','object_missing',
    'profile_photo_column_failed','photo_rpc_failed','unsupported_or_corrupt_photo',
    'source_too_large','output_too_large','network_or_cors_failed','operation_failed')),
  http_status integer check (http_status between 0 and 599),
  error_code text check (error_code ~ '^[A-Za-z0-9_]{1,64}$')
);
create index staff_photo_diagnostics_actor_time
  on public.staff_photo_diagnostics(actor_id, occurred_at);
alter table public.staff_photo_diagnostics enable row level security;
revoke all on public.staff_photo_diagnostics from public, anon, authenticated;
grant select on public.staff_photo_diagnostics to authenticated;
create policy staff_photo_diagnostics_admin_read
  on public.staff_photo_diagnostics for select to authenticated
  using (clearance_private.actor_role() = 'admin');

create function public.record_staff_photo_failure(
  p_stage text, p_exception_type text, p_reason text,
  p_http_status integer default null, p_error_code text default null
) returns void language plpgsql security definer set search_path = '' as $$
declare actor uuid := auth.uid();
begin
  if actor is null or clearance_private.actor_role() is null then
    raise exception 'Action unavailable.' using errcode = '42501';
  end if;
  -- Serialize this user's reports so parallel requests cannot exceed the cap.
  perform pg_advisory_xact_lock(hashtextextended('photo_diagnostics:' || actor::text, 0));
  if (select count(*) from public.staff_photo_diagnostics
      where actor_id = actor and occurred_at > now() - interval '1 minute') >= 20
    or (select count(*) from public.staff_photo_diagnostics
      where actor_id = actor and occurred_at > now() - interval '1 day') >= 100 then
    return;
  end if;
  insert into public.staff_photo_diagnostics
    (actor_id, stage, exception_type, reason, http_status, error_code)
  values (actor, p_stage, p_exception_type, p_reason, p_http_status, p_error_code);
end;
$$;
revoke all on function public.record_staff_photo_failure(text,text,text,integer,text)
  from public, anon, authenticated;
grant execute on function public.record_staff_photo_failure(text,text,text,integer,text)
  to authenticated;
select cron.schedule('staff-photo-diagnostics-retention', '47 3 * * *',
  $job$delete from public.staff_photo_diagnostics
    where occurred_at < now() - interval '14 days'$job$);
notify pgrst, 'reload schema';
commit;
