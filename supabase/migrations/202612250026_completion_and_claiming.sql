-- Apply ONCE after 025, as one script in Supabase SQL Editor.
begin;

-- Keep existing release rows and the existing Flutter table name working.
-- There is only one physical release record per request.
alter table public.request_releases rename to releases;
create view public.request_releases with (security_invoker=true) as
  select * from public.releases;
revoke all on public.request_releases from public,anon,authenticated,service_role;
grant select on public.request_releases to authenticated;

create function clearance_private.all_steps_approved(p_request uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.clearance_approvals where request_id=p_request)
    and not exists(select 1 from public.clearance_approvals where request_id=p_request and status<>'approved')
    and not exists(select 1 from public.request_holds where request_id=p_request and resolved_at is null);
$$;

-- Enforce completion even if another server operation writes the request.
-- The existing hold guard also locks the parent request, serializing completion
-- with new/reopened holds. Step changes below use the same parent lock.
create function clearance_private.completion_guard() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if new.status='completed' or new.completed_at is not null then
    if new.completed_at is null or new.completed_by is null
      or not clearance_private.all_steps_approved(new.id) then
      raise exception 'Completion requires final confirmation, every step approved, and no open hold.';
    end if;
  end if;
  return new;
end;
$$;
create trigger completion_guard before insert or update on public.clearance_requests
  for each row execute function clearance_private.completion_guard();

create function clearance_private.completed_steps_guard() returns trigger
language plpgsql security definer set search_path='' as $$
declare parent uuid;
begin
  if tg_op='UPDATE' and new.request_id<>old.request_id then
    raise exception 'An approval cannot be moved to another request.';
  end if;
  parent:=case when tg_op='DELETE' then old.request_id else new.request_id end;
  perform 1 from public.clearance_requests where id=parent for update;
  if exists(select 1 from public.clearance_requests where id=parent
      and (status='completed' or completed_at is not null)) then
    raise exception 'Completed approval records cannot be changed.';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$$;
create trigger completed_steps_guard before insert or update or delete on public.clearance_approvals
  for each row execute function clearance_private.completed_steps_guard();

create table public.completed_comments (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.clearance_requests(id),
  comment text not null check(length(btrim(comment)) between 1 and 2000),
  attachment_path text unique references public.request_attachments(file_path),
  created_at timestamptz not null default clock_timestamp()
);
create index completed_comments_request on public.completed_comments(request_id,created_at);
alter table public.completed_comments enable row level security;
revoke all on public.completed_comments from public,anon,authenticated,service_role;
grant select on public.completed_comments to authenticated;
create policy completed_comments_flow_read on public.completed_comments for select to authenticated
  using(clearance_private.can_read_deficiencies(request_id));

-- A draft is private until Storage succeeds. Reuse reservation/cleanup instead
-- of creating a second bucket, file limit or retention system.
alter table public.request_attachments add column completion_comment text
  check(length(btrim(completion_comment)) between 1 and 2000);
alter table public.audit_log add column completed_comment_id uuid references public.completed_comments(id);
alter table public.audit_log drop constraint audit_log_action_check;
alter table public.audit_log add constraint audit_log_action_check check(action in (
  'submitted','verified','approved','rejected','confirmed','resubmitted','released',
  'deficiency_added','deficiency_resolved','comment_added','completed_comment_added',
  'attachment_uploaded','attachment_removed','attachment_expired','attachment_abandoned','attachment_viewed'));
alter table public.audit_log add constraint audit_completed_comment_check check(
  (action='completed_comment_added')=(completed_comment_id is not null));
drop policy audit_read on public.audit_log;
create policy audit_read on public.audit_log for select to authenticated using (
  case when deficiency_id is not null or attachment_id is not null
    or comment_id is not null or completed_comment_id is not null
    then clearance_private.can_read_deficiencies(request_id)
    else clearance_private.can_read_request(request_id) end);

create function clearance_private.completed_comment_recorded() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  insert into public.audit_log(request_id,actor_role,action,completed_comment_id)
    values(new.request_id,'student','completed_comment_added',new.id);
  -- Do not copy the comment, claimant documents or file names into notifications.
  return new;
end;
$$;
create trigger completed_comment_recorded after insert on public.completed_comments
  for each row execute function clearance_private.completed_comment_recorded();

create function clearance_private.completed_comment_list(p_request uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'comment',c.comment,
    'created_at',c.created_at,'attachment_id',a.id,
    'attachment_available',coalesce(a.state='ready',false)) order by c.created_at,c.id),'[]'::jsonb)
  from public.completed_comments c left join public.request_attachments a
    on a.file_path=c.attachment_path and a.request_id=c.request_id
  where c.request_id=p_request;
$$;

-- Preserve the original reference validation, failure budget and row locking.
alter function public.attachment_student(text,text,text,text,uuid,text,integer,text) set schema clearance_private;
alter function clearance_private.attachment_student(text,text,text,text,uuid,text,integer,text) rename to attachment_before_claiming;
revoke all on function clearance_private.attachment_before_claiming(text,text,text,text,uuid,text,integer,text)
  from public,anon,authenticated,service_role;
create function public.attachment_student(
  p_reference text,p_ip_hash text,p_device_hash text,p_action text,
  p_attachment_id uuid default null,p_name text default null,p_size integer default null,
  p_extension text default null,p_comment text default null
) returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb; req public.clearance_requests%rowtype; item public.request_attachments%rowtype;
  comment_id uuid;
begin
  if p_action not in ('completed-comment','completed-reserve','completed-list') then
    return clearance_private.attachment_before_claiming(p_reference,p_ip_hash,p_device_hash,
      p_action,p_attachment_id,p_name,p_size,p_extension);
  end if;
  result:=clearance_private.attachment_before_claiming(p_reference,p_ip_hash,p_device_hash,'list');
  if not (result ? 'files') then return '{}'::jsonb; end if;
  -- The delegated lookup already holds this request lock until commit.
  select * into req from public.clearance_requests where upper(reference_code)=upper(btrim(p_reference));
  if p_action='completed-list' then
    return jsonb_build_object('comments',clearance_private.completed_comment_list(req.id));
  end if;
  if req.status<>'completed' or req.completed_at is null
    or not clearance_private.all_steps_approved(req.id)
    or exists(select 1 from public.releases where request_id=req.id) then return '{}'::jsonb; end if;
  if p_comment is null or length(btrim(p_comment)) not between 1 and 2000 then
    return jsonb_build_object('error','Enter a comment of 1 to 2000 characters.');
  end if;
  if p_action='completed-comment' then
    insert into public.completed_comments(request_id,comment) values(req.id,btrim(p_comment)) returning id into comment_id;
    return jsonb_build_object('id',comment_id,'saved',true);
  end if;
  -- Files share the original ten-file cap and 180-days-after-completion deadline.
  if req.completed_at<=clock_timestamp()-interval '180 days' then return '{}'::jsonb; end if;
  if (select count(*) from public.request_attachments where request_id=req.id and state<>'deleted')>=10 then
    return jsonb_build_object('error','A request can have at most 10 files.');
  end if;
  if p_extension is null or p_extension not in ('jpg','png','pdf') or p_size is null
    or p_size not between 1 and 5242880 or p_name is null or length(p_name) not between 1 and 200
    then return '{}'::jsonb; end if;
  item.id:=gen_random_uuid();
  insert into public.request_attachments(id,request_id,uploader_kind,file_path,original_name,size,completion_comment)
    values(item.id,req.id,'student',req.id||'/'||item.id||'.'||p_extension,p_name,p_size,btrim(p_comment))
    returning * into item;
  return jsonb_build_object('id',item.id,'file_path',item.file_path);
end;
$$;

alter function public.attachment_finalize(uuid) set schema clearance_private;
alter function clearance_private.attachment_finalize(uuid) rename to finalize_before_claiming;
revoke all on function clearance_private.finalize_before_claiming(uuid) from public,anon,authenticated,service_role;
create function public.attachment_finalize(p_id uuid) returns boolean
language plpgsql security definer set search_path='' as $$
declare item public.request_attachments%rowtype; req public.clearance_requests%rowtype;
begin
  select * into item from public.request_attachments where id=p_id;
  if not found then return false; end if;
  select * into req from public.clearance_requests where id=item.request_id for update;
  select * into item from public.request_attachments where id=p_id for update;
  if item.state='ready' then return true; end if;
  if item.completion_comment is null then return clearance_private.finalize_before_claiming(p_id); end if;
  if item.state<>'pending' then return false; end if;
  -- Recheck after the upload: release, retention and pending upload can race.
  if req.status<>'completed' or req.completed_at is null
    or req.completed_at<=clock_timestamp()-interval '180 days'
    or not clearance_private.all_steps_approved(req.id)
    or exists(select 1 from public.releases where request_id=req.id)
    or item.created_at<clock_timestamp()-interval '10 minutes' then
    update public.request_attachments set state='deleting',deletion_reason='abandoned',completion_comment=null where id=item.id;
    return false;
  end if;
  if not exists(select 1 from storage.objects where bucket_id='request-attachments' and name=item.file_path)
    then return false; end if;
  insert into public.completed_comments(request_id,comment,attachment_path)
    values(req.id,item.completion_comment,item.file_path);
  update public.request_attachments set state='ready',completion_comment=null where id=item.id;
  insert into public.audit_log(request_id,actor_role,action,attachment_id)
    values(req.id,'student','attachment_uploaded',item.id);
  return true;
end;
$$;

-- QR payload is ONLY the canonical reference number, never a URL or identity.
-- Both fresh and already-released clearances are recognized; can_release is false
-- for a used QR. Only Registrar/Admin can retrieve the identity behind a QR.
create function public.verify_qr(p_reference text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare req public.clearance_requests%rowtype; released public.releases%rowtype;
  approvers jsonb; valid boolean;
begin
  if coalesce(clearance_private.actor_role(),'') not in ('registrar','admin') then
    raise exception 'Action unavailable.';
  end if;
  if p_reference is null or upper(btrim(p_reference)) !~ '^EVSU-([23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{4}-){2}[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{4}$'
    then return jsonb_build_object('valid',false,'released',false,'can_release',false); end if;
  select * into req from public.clearance_requests where upper(reference_code)=upper(btrim(p_reference)) for share;
  if not found then return jsonb_build_object('valid',false,'released',false,'can_release',false); end if;
  select * into released from public.releases where request_id=req.id;
  valid:=req.status='completed' and req.completed_at is not null and clearance_private.all_steps_approved(req.id);
  select coalesce(jsonb_agg(jsonb_build_object('step_order',step_order,'position_name',position_name,
    'approver_name',approver_name,'approver_position',approver_position,'acted_at',acted_at,
    'acted_for_name',acted_for_name,'acted_for_position',acted_for_position) order by step_order),'[]'::jsonb)
    into approvers from public.clearance_approvals where request_id=req.id and status='approved';
  return jsonb_build_object('valid',valid,'request_id',req.id,'reference_code',req.reference_code,
    'student_name',req.student_name,'status',case when released.request_id is not null then 'released' else req.status end,
    'completed_at',req.completed_at,'approvers',approvers,'released',released.request_id is not null,
    'released_at',released.released_at,'can_release',valid and released.request_id is null,
    'qr_content',case when valid then req.reference_code else null end,
    'completed_comments',clearance_private.completed_comment_list(req.id));
end;
$$;

create or replace function public.release_clearance_request(p_request_id uuid,p_claimant_name text,p_id_checked boolean,p_note text default null,p_pin text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare stamp timestamptz;
begin
  if coalesce(clearance_private.actor_role(),'') not in ('admin','registrar') then raise exception 'Action unavailable.'; end if;
  -- Locks request; the existing authority check also rejects duplicate release.
  perform clearance_private.approval_authority(auth.uid(),p_request_id,'release');
  if not clearance_private.all_steps_approved(p_request_id)
    or not exists(select 1 from public.clearance_requests where id=p_request_id and completed_at is not null)
    then raise exception 'Action unavailable.'; end if;
  if p_claimant_name is null or length(btrim(p_claimant_name)) not between 1 and 150
    or p_id_checked is null or length(p_note)>2000 then raise exception 'Enter valid claimant details.'; end if;
  if not clearance_private.check_approval_pin(p_request_id,'release',p_pin) then
    return jsonb_build_object('error','Invalid or expired PIN. Request a new PIN if needed.');
  end if;
  insert into public.releases(request_id,claimant_name,id_checked,note,released_by)
    values(p_request_id,btrim(p_claimant_name),p_id_checked,nullif(btrim(p_note),''),auth.uid()) returning released_at into stamp;
  insert into public.audit_log(request_id,actor_id,actor_role,action,remarks,occurred_at)
    values(p_request_id,auth.uid(),clearance_private.actor_role(),'released',nullif(btrim(p_note),''),stamp);
  return jsonb_build_object('request_id',p_request_id,'status','released','released_at',stamp);
end;
$$;

alter function public.student_lookup_reference(text,text,text) set schema clearance_private;
alter function clearance_private.student_lookup_reference(text,text,text) rename to lookup_before_claiming;
revoke all on function clearance_private.lookup_before_claiming(text,text,text) from public,anon,authenticated,service_role;
create function public.student_lookup_reference(p_reference text,p_ip_hash text,p_device_hash text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb; requests jsonb;
begin
  result:=clearance_private.lookup_before_claiming(p_reference,p_ip_hash,p_device_hash);
  select coalesce(jsonb_agg(r || jsonb_build_object(
    'qr_eligible',req.status='completed' and req.completed_at is not null and clearance_private.all_steps_approved(req.id),
    'qr_content',case when req.status='completed' and req.completed_at is not null
      and clearance_private.all_steps_approved(req.id) then req.reference_code else null end,
    'released',rel.request_id is not null,'released_at',rel.released_at,
    'can_add_completed_comment',req.status='completed' and req.completed_at is not null
      and clearance_private.all_steps_approved(req.id) and rel.request_id is null,
    'completed_comments',clearance_private.completed_comment_list(req.id))),'[]'::jsonb)
    into requests from jsonb_array_elements(result->'requests') r
      join public.clearance_requests req on req.id=(r->>'request_id')::uuid
      left join public.releases rel on rel.request_id=req.id;
  return result || jsonb_build_object('requests',requests);
end;
$$;

revoke all on function clearance_private.all_steps_approved(uuid),clearance_private.completion_guard(),
  clearance_private.completed_steps_guard(),clearance_private.completed_comment_recorded(),
  clearance_private.completed_comment_list(uuid) from public,anon,authenticated,service_role;
revoke all on function public.attachment_student(text,text,text,text,uuid,text,integer,text,text),
  public.attachment_finalize(uuid),public.student_lookup_reference(text,text,text) from public,anon,authenticated,service_role;
grant execute on function public.attachment_student(text,text,text,text,uuid,text,integer,text,text),
  public.attachment_finalize(uuid),public.student_lookup_reference(text,text,text) to service_role;
revoke all on function public.verify_qr(text),public.release_clearance_request(uuid,text,boolean,text,text)
  from public,anon,authenticated,service_role;
grant execute on function public.verify_qr(text),public.release_clearance_request(uuid,text,boolean,text,text) to authenticated;
notify pgrst,'reload schema';
commit;
