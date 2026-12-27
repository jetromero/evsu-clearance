-- Apply once after 030. Use the same effective office authority for
-- queues, notifications, holds and decisions. Message text is unchanged.
begin;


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
      cross join public.clearance_approvals a
      where a.request_id = req.id and a.step_order = req.current_step_order
        and a.status = 'pending' and p.role = 'staff'
        and p.is_active and not p.must_change_password
        and clearance_private.has_step_authority(p.id,a.position_id,req.department_id,a.is_department_scoped)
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

create or replace function clearance_private.queue_daily_reminders()
returns void language plpgsql security definer set search_path = '' as $$
declare person record; daily_key text;
begin
  for person in
    select p.id, count(*) as pending_count,
      count(*) filter (where a.became_actionable_at <= now() - interval '120 hours') as overdue_count
    from public.profiles p
    join public.clearance_approvals a on a.status = 'pending'
    join public.clearance_requests r on r.id = a.request_id and r.current_step_order = a.step_order
    where p.role = 'staff' and p.is_active and not p.must_change_password
      and r.status = 'in_progress' and r.registrar_verified_at is not null
      and clearance_private.has_step_authority(p.id,a.position_id,r.department_id,a.is_department_scoped)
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

create or replace function public.has_pending_clearance(p_profile_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profiles p
    join public.clearance_approvals a on a.status = 'pending'
    join public.clearance_requests r on r.id = a.request_id and r.current_step_order = a.step_order
    where p.id = p_profile_id and p.role = 'staff' and p.is_active and not p.must_change_password
      and r.status = 'in_progress' and r.registrar_verified_at is not null
      and clearance_private.has_step_authority(p.id,a.position_id,r.department_id,a.is_department_scoped)
      and not exists (select 1 from public.clearance_approvals earlier
        where earlier.request_id = r.id and earlier.step_order < a.step_order and earlier.status <> 'approved')
  );
$$;

create or replace function clearance_private.comment_recorded() returns trigger
language plpgsql security definer set search_path='' as $$
declare person record; message constant text := 'A signatory added a note. Open the system to view it';
begin
  if new.step_id is not null and not exists(select 1 from public.clearance_approvals
    where id=new.step_id and request_id=new.request_id) then raise exception 'Step belongs to another request.'; end if;
  insert into public.audit_log(request_id,actor_id,actor_role,action,comment_id)
    select new.request_id,p.id,p.role,'comment_added',new.id from public.profiles p where p.id=new.author;
  -- Fixed text only; no comment body, hold type, deadlines or academic details.
  insert into public.notification_log(request_id,channel,notification_type,recipient,
    deduplication_key,title,body,student_email)
    select r.id,'email','request_status',r.email,'note:'||new.id||':email',
      'Clearance request note',message,jsonb_build_object('action','note_added',
      'reference',r.reference_code,'role',null,'step',null,'total',0,'next_role',null)
    from public.clearance_requests r where r.id=new.request_id;
  for person in select p.id from public.profiles p join public.clearance_requests r on r.id=new.request_id
    where p.is_active and not p.must_change_password and p.id<>new.author
    and (p.role in ('admin','registrar') or (p.role='staff' and exists(
      select 1 from public.clearance_approvals a where a.request_id=r.id
      and clearance_private.has_step_authority(p.id,a.position_id,r.department_id,a.is_department_scoped))))
  loop
    insert into public.in_app_notifications(recipient_profile_id,type,title,body,request_id,event_key)
      values(person.id,'request_note','Clearance request note',message,new.request_id,'note:'||new.id);
    perform clearance_private.queue_notification('note:'||new.id||':'||person.id,
      'request_status','Clearance request note',message,person.id,new.request_id);
  end loop;
  return new;
end;
$$;

create or replace function clearance_private.finalize_before_claiming(p_id uuid) returns boolean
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
    where p.is_active and not p.must_change_password and (p.role='registrar' or
      exists(select 1 from public.request_deficiencies d
        where d.request_id=req.id and d.resolved_at is null and d.created_by=p.id)
      or (p.role='staff' and req.status='in_progress' and exists(
        select 1 from public.clearance_approvals a where a.request_id=req.id
          and a.step_order=req.current_step_order
          and clearance_private.has_step_authority(p.id,a.position_id,req.department_id,a.is_department_scoped)))
    ) and (p.role in ('admin','registrar') or (p.role='staff' and exists(
      select 1 from public.clearance_approvals a where a.request_id=req.id and clearance_private.has_step_authority(p.id,a.position_id,req.department_id,a.is_department_scoped))))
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

create or replace function public.add_request_deficiency(
  p_request_id uuid, p_type text, p_remarks text, p_expected_status text,
  p_subject_code text default null, p_subject_title text default null,
  p_term_received text default null, p_deadline date default null,
  p_description text default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor public.profiles%rowtype; kind public.deficiency_types%rowtype;
  item public.request_deficiencies%rowtype;
begin
  actor := clearance_private.lock_deficiency_request(p_request_id, p_expected_status, p_remarks);
  select * into kind from public.deficiency_types where code = p_type and is_active for share;
  if not found then raise exception 'Choose an active deficiency type.'; end if;
  if actor.role = 'staff' then
    perform 1 from public.deficiency_type_positions
      where type = kind.code and position_id in (
        select a.position_id from public.clearance_approvals a
        join public.clearance_requests r on r.id=a.request_id
        where r.id=p_request_id and clearance_private.has_step_authority(
          actor.id,a.position_id,r.department_id,a.is_department_scoped)) for share;
    if not found then raise exception 'Your position is not permitted for this deficiency type.'; end if;
  end if;
  if kind.requires_academic_details and (
    coalesce(p_subject_code, '') !~ '[^[:space:]]' or coalesce(p_subject_title, '') !~ '[^[:space:]]'
    or coalesce(p_term_received, '') !~ '[^[:space:]]'
  ) then raise exception 'Subject code, subject title, and term received are required.'; end if;
  if not kind.requires_academic_details and coalesce(p_description, '') !~ '[^[:space:]]' then
    raise exception 'A description is required for this deficiency type.';
  end if;
  insert into public.request_deficiencies(request_id, type, subject_code, subject_title,
    term_received, deadline, description, remarks, created_by)
  values (p_request_id, kind.code, nullif(btrim(p_subject_code), ''), nullif(btrim(p_subject_title), ''),
    nullif(btrim(p_term_received), ''), p_deadline, nullif(btrim(p_description), ''), btrim(p_remarks), actor.id)
  returning * into item;
  insert into public.audit_log(request_id, actor_id, actor_role, action, remarks, occurred_at, deficiency_id)
  values (item.request_id, actor.id, actor.role, 'deficiency_added', item.remarks, item.created_at, item.id);
  return jsonb_build_object('deficiency_id', item.id, 'request_id', item.request_id, 'created_at', item.created_at);
end;
$$;

notify pgrst,'reload schema';
commit;
