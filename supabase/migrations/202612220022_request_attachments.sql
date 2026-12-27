-- Apply ONCE after 021. Storage bytes are removed through the Storage API,
-- never by deleting storage.objects (which would leave the actual file behind).
begin;
create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('request-attachments','request-attachments',false,5242880,
  array['image/jpeg','image/png','application/pdf']);

-- RESTRICTIVE policies also protect this bucket from any broader existing
-- permissive policy. Only the server's service role can access its objects.
create policy request_attachments_server_only on storage.objects as restrictive
  for all to anon, authenticated
  using (bucket_id <> 'request-attachments')
  with check (bucket_id <> 'request-attachments');

create table public.request_attachments (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.clearance_requests(id),
  uploader_kind text not null check (uploader_kind in ('student','staff')),
  file_path text not null unique,
  original_name text not null check (length(original_name) between 1 and 200),
  size integer not null check (size between 1 and 5242880),
  created_at timestamptz not null default clock_timestamp(),
  state text not null default 'pending' check (state in ('pending','ready','deleting','deleted')),
  deletion_reason text check (deletion_reason in ('student','expired','abandoned')),
  deleted_at timestamptz,
  check (file_path ~ ('^' || request_id::text || '/' || id::text || '\.(jpg|png|pdf)$')),
  check ((state = 'deleted') = (deleted_at is not null))
);
create index attachments_request on public.request_attachments(request_id,created_at);
create index attachments_cleanup on public.request_attachments(state,created_at);
alter table public.request_attachments enable row level security;
revoke all on public.request_attachments from public, anon, authenticated, service_role;
grant select on public.request_attachments to authenticated;
create policy attachments_flow_read on public.request_attachments for select to authenticated
  using (state='ready' and clearance_private.can_read_deficiencies(request_id));
-- No direct client writes. Pending reservations count toward the 10-file cap.

alter table public.audit_log add column attachment_id uuid references public.request_attachments(id);
alter table public.audit_log drop constraint audit_log_action_check;
alter table public.audit_log add constraint audit_log_action_check check (action in (
  'submitted','verified','approved','rejected','confirmed','resubmitted',
  'deficiency_added','deficiency_resolved','attachment_uploaded',
  'attachment_removed','attachment_expired','attachment_abandoned','attachment_viewed'
));
alter table public.audit_log drop constraint audit_log_actor_role_check;
alter table public.audit_log add constraint audit_log_actor_role_check
  check (actor_role in ('student','staff','registrar','admin','system'));
alter table public.audit_log drop constraint audit_log_check;
alter table public.audit_log add constraint audit_log_actor_identity_check
  check ((actor_role in ('student','system')) = (actor_id is null));
alter table public.audit_log add constraint audit_attachment_action_check check (
  (action in ('attachment_uploaded','attachment_removed','attachment_expired',
    'attachment_abandoned','attachment_viewed')) = (attachment_id is not null)
);
drop policy audit_read on public.audit_log;
create policy audit_read on public.audit_log for select to authenticated using (
  case when deficiency_id is not null or attachment_id is not null
    then clearance_private.can_read_deficiencies(request_id)
    else clearance_private.can_read_request(request_id) end
);
alter table public.in_app_notifications drop constraint in_app_notifications_type_check;
alter table public.in_app_notifications add constraint in_app_notifications_type_check
  check (type in ('new_request','ready_for_confirmation','request_resubmitted',
    'step_reached','overdue_reminder','student_proof_uploaded'));

-- Called before reading an upload body. All attempts, including malformed files,
-- consume the IP budget. Lookup failures also use the existing shared limit.
create function public.attachment_rate_limit(p_ip_hash text) returns boolean
language plpgsql security definer set search_path='' as $$
begin
  if p_ip_hash is null or p_ip_hash !~ '^[0-9a-f]{64}$' then return false; end if;
  perform pg_advisory_xact_lock(hashtextextended('attachments/ip/'||p_ip_hash,0));
  if (select count(*) from clearance_private.student_access_events
      where kind='attachment' and ip_hash=p_ip_hash
      and created_at>clock_timestamp()-interval '15 minutes') >= 60 then return false; end if;
  insert into clearance_private.student_access_events(kind,ip_hash) values('attachment',p_ip_hash);
  return true;
end;
$$;

create function public.attachment_student(
  p_reference text, p_ip_hash text, p_device_hash text, p_action text,
  p_attachment_id uuid default null, p_name text default null,
  p_size integer default null, p_extension text default null
) returns jsonb language plpgsql security definer set search_path='' as $$
declare req public.clearance_requests%rowtype; item public.request_attachments%rowtype;
  result jsonb; stamp timestamptz;
begin
  if p_ip_hash is null or p_ip_hash !~ '^[0-9a-f]{64}$'
    or p_device_hash is null or p_device_hash !~ '^[0-9a-f]{64}$' then return '{}'::jsonb; end if;
  perform pg_advisory_xact_lock(hashtextextended('lookup/ip/'||p_ip_hash,0));
  perform pg_advisory_xact_lock(hashtextextended('lookup/device/'||p_device_hash,0));
  stamp:=clock_timestamp();
  if (select count(*) from clearance_private.student_access_events where kind='lookup'
      and ip_hash=p_ip_hash and created_at>stamp-interval '15 minutes')>=5
    or (select count(*) from clearance_private.student_access_events where kind='lookup'
      and device_hash=p_device_hash and created_at>stamp-interval '15 minutes')>=5
    then return '{}'::jsonb; end if;
  select * into req from public.clearance_requests
    where upper(reference_code)=upper(btrim(p_reference))
      and upper(btrim(p_reference)) ~ '^EVSU-([23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{4}-){2}[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{4}$'
    for update;
  if not found then
    insert into clearance_private.student_access_events(kind,ip_hash,device_hash)
      values('lookup',p_ip_hash,p_device_hash);
    return '{}'::jsonb;
  end if;
  if p_action='list' then
    select coalesce(jsonb_agg(jsonb_build_object('id',id,'original_name',original_name,
      'size',size,'created_at',created_at) order by created_at),'[]'::jsonb) into result
      from public.request_attachments where request_id=req.id and uploader_kind='student' and state='ready';
    return jsonb_build_object('files',result,'can_modify',req.completed_at is null
      and req.status in ('submitted','in_progress','awaiting_final_confirmation','rejected'));
  end if;
  if p_action='reserve' then
    if req.completed_at is not null or req.status not in
      ('submitted','in_progress','awaiting_final_confirmation','rejected') then return '{}'::jsonb; end if;
    if (select count(*) from public.request_attachments where request_id=req.id and state<>'deleted')>=10 then
      return jsonb_build_object('error','A request can have at most 10 files.');
    end if;
    if p_extension is null or p_extension not in ('jpg','png','pdf') then return '{}'::jsonb; end if;
    item.id:=gen_random_uuid();
    insert into public.request_attachments(id,request_id,uploader_kind,file_path,original_name,size)
    values(item.id,req.id,'student',req.id||'/'||item.id||'.'||p_extension,p_name,p_size)
    returning * into item;
  elsif p_action in ('remove','view') then
    select * into item from public.request_attachments where id=p_attachment_id
      and request_id=req.id and uploader_kind='student' and state='ready' for update;
    if not found then return '{}'::jsonb; end if;
    if p_action='remove' then
      if req.completed_at is not null or req.status not in
        ('submitted','in_progress','awaiting_final_confirmation','rejected') then return '{}'::jsonb; end if;
      update public.request_attachments set state='deleting',deletion_reason='student' where id=item.id;
    else
      insert into public.audit_log(request_id,actor_role,action,attachment_id)
        values(req.id,'student','attachment_viewed',item.id);
    end if;
  else return '{}'::jsonb;
  end if;
  return jsonb_build_object('id',item.id,'file_path',item.file_path);
end;
$$;

-- This RPC runs with the STAFF JWT, not a supplied profile ID. Only the Edge
-- Function can turn the returned path into a signed URL (Storage RLS denies it).
create function public.attachment_staff_path(p_attachment_id uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare item public.request_attachments%rowtype;
begin
  select * into item from public.request_attachments where id=p_attachment_id and state='ready';
  if not found or not clearance_private.can_read_deficiencies(item.request_id) then
    raise exception 'Attachment unavailable.';
  end if;
  insert into public.audit_log(request_id,actor_role,actor_id,action,attachment_id)
    values(item.request_id,clearance_private.actor_role(),auth.uid(),'attachment_viewed',item.id);
  return jsonb_build_object('id',item.id,'file_path',item.file_path);
end;
$$;

create function public.attachment_finalize(p_id uuid) returns boolean
language plpgsql security definer set search_path='' as $$
declare item public.request_attachments%rowtype; req public.clearance_requests%rowtype;
  person record; event text; message constant text := 'A student uploaded a proof. Open the system to view it';
begin
  select * into item from public.request_attachments where id=p_id;
  if not found then return false; end if;
  -- Same request-first lock order as reservation/removal/retention and workflow.
  select * into req from public.clearance_requests where id=item.request_id for update;
  select * into item from public.request_attachments where id=p_id for update;
  if item.state='ready' then return true; end if; -- retry never duplicates notices
  if item.state<>'pending' then return false; end if;
  if req.completed_at is not null or req.status not in
    ('submitted','in_progress','awaiting_final_confirmation','rejected')
    or item.created_at<clock_timestamp()-interval '10 minutes' then
    update public.request_attachments set state='deleting',deletion_reason='abandoned' where id=item.id;
    return false;
  end if;
  if not exists(select 1 from storage.objects where bucket_id='request-attachments' and name=item.file_path)
    then return false; end if;
  update public.request_attachments set state='ready' where id=item.id;
  insert into public.audit_log(request_id,actor_role,action,attachment_id)
    values(req.id,'student','attachment_uploaded',item.id);
  event:='attachment:'||item.id;
  for person in
    select distinct p.id,p.email from public.profiles p
    where p.is_active and not p.must_change_password and (
      exists(select 1 from public.request_deficiencies d
        where d.request_id=req.id and d.resolved_at is null and d.created_by=p.id)
      or (p.role='staff' and req.status='in_progress' and exists(
        select 1 from public.clearance_approvals a where a.request_id=req.id
          and a.step_order=req.current_step_order and a.position_id=p.position_id
          and (not a.is_department_scoped or p.department_id=req.department_id)))
    ) and (p.role in ('admin','registrar') or (p.role='staff' and exists(
      select 1 from public.clearance_approvals a where a.request_id=req.id and a.position_id=p.position_id
        and (not a.is_department_scoped or p.department_id=req.department_id))))
  loop
    insert into public.in_app_notifications(recipient_profile_id,type,title,body,request_id,event_key)
      values(person.id,'student_proof_uploaded','Student proof uploaded',message,req.id,event)
      on conflict(recipient_profile_id,event_key) do nothing;
    -- Only the requested email and bell; existing push behavior is unchanged.
    insert into public.notification_log(request_id,profile_id,channel,notification_type,
      recipient,deduplication_key,title,body)
      values(req.id,person.id,'email','request_status',person.email,event||':'||person.id||':email',
        'Student proof uploaded',message) on conflict(deduplication_key) do nothing;
  end loop;
  return true;
end;
$$;

-- Mark first, delete bytes using Storage, acknowledge last. Failed deletions stay
-- queued. Tombstones retain the audit relationship and never count as live files.
create function public.attachment_cleanup_batch() returns jsonb
language plpgsql security definer set search_path='' as $$
declare req record; result jsonb;
begin
  for req in select r.id from public.clearance_requests r where exists(
    select 1 from public.request_attachments a where a.request_id=r.id and (
      (a.state='ready' and r.completed_at<=clock_timestamp()-interval '180 days')
      or (a.state='pending' and a.created_at<clock_timestamp()-interval '1 hour')))
    order by r.id limit 100 for update skip locked
  loop
    update public.request_attachments a set state='deleting',deletion_reason=case
      when a.state='pending' then 'abandoned' else 'expired' end
    from public.clearance_requests r where r.id=req.id and a.request_id=r.id and (
      (a.state='ready' and r.completed_at<=clock_timestamp()-interval '180 days')
      or (a.state='pending' and a.created_at<clock_timestamp()-interval '1 hour'));
  end loop;
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'file_path',file_path)),'[]'::jsonb)
    into result from (select id,file_path from public.request_attachments
      where state='deleting' order by created_at,id limit 100) batch;
  delete from clearance_private.student_access_events
    where kind='attachment' and created_at<clock_timestamp()-interval '1 day';
  return result;
end;
$$;

create function public.attachment_deleted(p_id uuid) returns boolean
language plpgsql security definer set search_path='' as $$
declare item public.request_attachments%rowtype;
begin
  select * into item from public.request_attachments where id=p_id for update;
  if not found then return false; end if;
  if item.state='deleted' then return true; end if;
  if item.state<>'deleting' then return false; end if;
  update public.request_attachments set state='deleted',deleted_at=clock_timestamp() where id=p_id;
  insert into public.audit_log(request_id,actor_role,action,attachment_id)
    values(item.request_id,case when item.deletion_reason='student' then 'student' else 'system' end,
      case item.deletion_reason when 'student' then 'attachment_removed'
        when 'expired' then 'attachment_expired' else 'attachment_abandoned' end,item.id);
  return true;
end;
$$;

revoke all on function public.attachment_rate_limit(text),
  public.attachment_student(text,text,text,text,uuid,text,integer,text),
  public.attachment_finalize(uuid),public.attachment_cleanup_batch(),public.attachment_deleted(uuid)
  from public,anon,authenticated;
grant execute on function public.attachment_rate_limit(text),
  public.attachment_student(text,text,text,text,uuid,text,integer,text),
  public.attachment_finalize(uuid),public.attachment_cleanup_batch(),public.attachment_deleted(uuid)
  to service_role;
revoke all on function public.attachment_staff_path(uuid) from public,anon,service_role;
grant execute on function public.attachment_staff_path(uuid) to authenticated;

-- Reuse the existing worker secret and Vault project URL used by notification
-- delivery. The cron command contains no credentials. Missing Vault setup fails
-- visibly in cron.job_run_details instead of silently skipping retention.
create function clearance_private.invoke_attachment_cleanup() returns void
language plpgsql security definer set search_path='' as $$
declare project_url text; worker_secret text;
begin
  select decrypted_secret into project_url from vault.decrypted_secrets where name='notification_project_url';
  select decrypted_secret into worker_secret from vault.decrypted_secrets where name='notification_worker_secret';
  if project_url is null or worker_secret is null then raise exception 'Worker Vault secrets are missing'; end if;
  perform net.http_post(url:=rtrim(project_url,'/')||'/functions/v1/cleanup-request-attachments',
    headers:=jsonb_build_object('Content-Type','application/json','Authorization','Bearer '||worker_secret),
    body:='{}'::jsonb,timeout_milliseconds:=120000);
end;
$$;
revoke all on function clearance_private.invoke_attachment_cleanup() from public,anon,authenticated;
select cron.schedule('clearance-attachment-cleanup','17 * * * *',
  'select clearance_private.invoke_attachment_cleanup();');
commit;
