"""Completion, reference-authorized claim documents, QR permissions and release races."""
import json
from concurrent.futures import ThreadPoolExecutor


def run(ctx):
    sql, rpc, uid, check, root = (ctx[k] for k in ('sql', 'rpc', 'uid', 'check', 'root'))
    sql((root / 'supabase/migrations/202612250026_completion_and_claiming.sql').read_text())
    request = sql("select id from public.clearance_requests where student_id='CHOICES-001';")
    reference = sql(f"select reference_code from public.clearance_requests where id='{request}';")
    check(sql(f"select count(*) from public.releases where request_id='{request}';")=='1', 'Migration preserves the existing release record')
    check(sql("select count(*) from pg_tables where schemaname in ('public','clearance_private') and not rowsecurity;")=='0', 'All physical tables still have RLS')
    # Earlier tests deliberately reuse this request through several lifecycle resets.
    sql(f"delete from public.releases where request_id='{request}';")
    sql("update public.app_settings set value='0' where key='approval_pin_grace_minutes';")
    base = dict(p_reference=reference, p_ip_hash='6'*64, p_device_hash='7'*64)
    def student(action, **args):
        return rpc('attachment_student', base | dict(p_action=action) | args, role='service_role')
    def reserve():
        return student('completed-reserve', p_comment='PRIVATE authorization instructions',
                       p_name='PRIVATE-ID.pdf', p_size=20, p_extension='pdf')
    def finalize(item):
        return sql(f"select public.attachment_finalize('{item['id']}');", role='service_role') == 't'
    def store(item):
        sql(f"insert into storage.objects(bucket_id,name) values('request-attachments','{item['file_path']}');")
    def qr(actor='registrar', ref=reference, error=None):
        return rpc('verify_qr', dict(p_reference=ref), role='authenticated', actor=uid(actor), error=error)
    def lookup():
        return rpc('student_lookup_reference', base, role='service_role')['requests'][0]
    def call(name, params, actor='registrar', error=None):
        args = ','.join(f'{k}=>{ctx["quote"](v)}' for k,v in params.items())
        raw = sql("set request.jwt.claims='{\"session_id\":\"claim-session\"}';" + f'select public.{name}({args});',
                  role='authenticated', actor=uid(actor), error=error)
        return json.loads(raw) if raw else None
    def issue(action):
        sql(f"update public.approval_pins set created_at=created_at-interval '61 seconds' where profile_id='{uid('registrar')}';")
        return rpc('issue_approval_pin', dict(p_profile=uid('registrar'), p_request=request,
                   p_action=action, p_code='123456', p_session='claim-session'), role='service_role')

    for role in ('anon', 'service_role'):
        rpc('verify_qr', dict(p_reference=reference), role=role, error='permission denied')
    for actor in ('accountant','disabled','password-required'):
        qr(actor, error='unavailable')
    sql("set request.jwt.claims='{\"amr\":[{\"method\":\"recovery\"}]}';" +
        f"select public.verify_qr('{reference}');", role='authenticated', actor=uid('admin'), error='unavailable')
    check(not qr()['valid'] and qr()['qr_content'] is None, 'Incomplete request has no valid QR')
    check(qr(ref='EVSU-QXNWG8FV') == qr(ref='EVSU-2222-2222-2222'), 'Malformed and missing QR have the same invalid result')
    check(reserve() == {} and student('completed-comment', p_comment='Too early') == {}, 'Claim documents require completion')
    sql(f"update public.clearance_approvals set status='pending',acted_by=null,acted_at=null where request_id='{request}' and step_order=3;")
    completion = f"update public.clearance_requests set status='completed',current_step_order=null,completed_at=now(),completed_by='{uid('registrar')}' where id='{request}';"
    sql(completion, error='every step approved')
    sql(f"update public.clearance_requests set status='in_progress',current_step_order=3,rejection_stage=null,rejection_remarks=null where id='{request}';")
    sql(f"update public.clearance_approvals set status='approved',acted_by='{uid('department_head')}',acted_at=now() where request_id='{request}' and step_order=3;")
    sql(f"update public.clearance_requests set status='awaiting_final_confirmation',current_step_order=null,rejection_stage=null,rejection_remarks=null where id='{request}';")
    rpc('add_request_hold', dict(p_request_id=request,p_type_id='unpaid_balance',p_body='PRIVATE hold',p_days_to_comply=2,p_expected_status='awaiting_final_confirmation'),
               role='authenticated', actor=uid('accountant'))
    sql(completion, error='open hold')
    # Resolve through the same fixture-only administrative update used by prior tests.
    sql(f"update public.request_holds set resolved_at=now(),resolved_by='{uid('registrar')}',resolution_note='Resolved for test' where request_id='{request}' and resolved_at is null;")
    issue('confirm')
    check(call('confirm_clearance_completion',dict(p_request_id=request,p_pin='123456'))['status']=='completed', 'Final confirmation completes only after all approvals and resolved holds')
    check(qr()['valid'] and qr('admin')['can_release'], 'Registrar and Admin can verify completed QR')
    check(qr(ref='  '+reference.lower()+'  ')['qr_content']==reference, 'QR payload is canonical reference only')
    check(len(qr()['approvers'])==3 and all(a['approver_name'] for a in qr()['approvers']), 'QR returns saved approver snapshots')
    sql(f"update public.clearance_approvals set status='pending',acted_by=null,acted_at=null where request_id='{request}';",error='cannot be changed')
    sql(f"delete from public.clearance_approvals where request_id='{request}';",error='cannot be changed')
    check(student('reserve',p_name='proof.pdf',p_size=20,p_extension='pdf')=={}, 'Ordinary proof upload remains closed after completion')
    check('error' in student('completed-comment',p_comment=' '), 'Blank completed comment rejected')
    text = student('completed-comment',p_comment='PRIVATE claimant note')
    check(text['saved'], 'Student can save a text-only completed comment')
    item = reserve()
    check(not finalize(item), 'Claim comment stays unpublished without Storage object')
    check(len(student('completed-list')['comments'])==1, 'Draft claim comment remains private')
    store(item)
    check(finalize(item) and finalize(item), 'Claim upload finalization succeeds idempotently')
    check(len(student('completed-list')['comments'])==2, 'Repeated finalize creates exactly one linked comment')
    comments = lookup()['completed_comments']
    check(len(comments)==2 and comments[1]['attachment_id']==item['id'] and comments[1]['attachment_available'], 'Reference lookup includes claim comment and attachment handle')
    check('attachment_path' not in json.dumps(comments) and lookup()['qr_content']==reference, 'Student lookup exposes neither storage paths nor QR personal data')
    check(all('approver_name' not in s for s in lookup()['steps']), 'Claim lookup preserves student approver-name privacy setting')
    check(student('remove',p_attachment_id=item['id'])=={}, 'Completed attachments remain immutable to students')
    for actor in ('accountant','registrar','admin'):
        check(rpc('attachment_staff_path',dict(p_attachment_id=item['id']),role='authenticated',actor=uid(actor))['id']==item['id'], 'Flow staff can securely request claim file')
        check(sql(f"select count(*) from public.completed_comments where request_id='{request}';",role='authenticated',actor=uid(actor))=='2', 'Flow staff can read completed comments')
    for actor in ('saso','disabled','password-required'):
        check(sql('select count(*) from public.completed_comments;',role='authenticated',actor=uid(actor))=='0', 'Unrelated or inactive staff cannot see claim comments')
    for table in ('releases','request_releases','completed_comments'):
        sql(f'select * from public.{table};',role='anon',error='permission denied')
        sql(f'insert into public.{table} default values;',role='authenticated',actor=uid('admin'),error='permission denied')
    rpc('attachment_student',base | dict(p_action='completed-comment',p_comment='Bypass'),role='authenticated',actor=uid('admin'),error='permission denied')
    other=sql(f"select reference_code from public.clearance_requests where id<>'{request}' and length(reference_code)=19 limit 1;")
    check(student('view',p_reference=other,p_attachment_id=item['id'])=={}, 'Another reference cannot read claim file')
    check(sql(f"select count(*) from public.audit_log where request_id='{request}' and action='completed_comment_added';")=='2', 'Completed comments audit exactly once')
    check(sql("select count(*) from public.notification_log where body like '%PRIVATE claimant%' or body like '%PRIVATE authorization%' or body like '%PRIVATE-ID%';")=='0', 'No claimant comment or file names leak into notifications')
    # All claim documents count toward the existing cap, including pending uploads.
    occupied = int(sql(f"select count(*) from public.request_attachments where request_id='{request}' and state<>'deleted';"))
    with ThreadPoolExecutor(max_workers=12) as pool:
        pending = list(pool.map(lambda _: reserve(), range(12)))
    check(sum('id' in p for p in pending)==10-occupied and sql(f"select count(*) from public.request_attachments where request_id='{request}' and state<>'deleted';")=='10', 'Concurrent completed uploads honor shared ten-file limit')
    race_item=next(p for p in pending if 'id' in p)
    store(race_item)
    release=dict(p_request_id=request,p_claimant_name='Claimant',p_id_checked=True,p_note='ID checked')
    check('error' in call('release_clearance_request',release), 'Release still requires PIN')
    issue('release')
    check('error' in call('release_clearance_request',release | dict(p_pin='999999')), 'Wrong release PIN rejected')
    # Two independent transactions contend for the same request; exactly one wins.
    def release_once(_):
        try:
            return call('release_clearance_request',release | dict(p_pin='123456'))
        except AssertionError as error:
            if 'Action unavailable' not in str(error): raise
            return None
    with ThreadPoolExecutor(max_workers=2) as pool:
        outcomes=list(pool.map(release_once,range(2)))
    check(sum(o is not None for o in outcomes)==1, 'Concurrent release permits exactly one winner')
    check(qr()['released'] and qr()['status']=='released' and not qr()['can_release'], 'Used QR reports Already released and cannot release again')
    check(sql(f"select count(*) from public.releases where request_id='{request}';")=='1' and sql(f"select count(*) from public.request_releases where request_id='{request}';",role='authenticated',actor=uid('registrar'))=='1', 'New releases table and old UI view refer to the same record')
    check(not finalize(race_item), 'Release during upload abandons pending claim file without publishing comment')
    check(student('completed-comment',p_comment='Too late')=={} and not lookup()['can_add_completed_comment'], 'Claim instructions close after release')
    check(sql(f"select actor_name is not null and actor_position is not null from public.audit_log where request_id='{request}' and action='released' order by occurred_at desc limit 1;")=='t', 'Release audit retains approver identity snapshot')
    sql(f"update public.clearance_requests set completed_at=now()-interval '181 days' where id='{request}';")
    cleanup=rpc('attachment_cleanup_batch',{},role='service_role')
    check(any(p['id']==item['id'] for p in cleanup), 'Claim files use existing 180-day retention worker')
    sql(f"delete from storage.objects where name='{item['file_path']}';")  # Storage API stub
    sql(f"select public.attachment_deleted('{item['id']}');",role='service_role')
    check(not lookup()['completed_comments'][1]['attachment_available'], 'Expired file preserves comment and audit but is no longer downloadable')
