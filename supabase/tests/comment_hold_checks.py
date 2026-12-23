"""Exercise migrated holds, permissions, completion guard and student lookup."""
import json
from concurrent.futures import ThreadPoolExecutor


def run(ctx):
    sql, rpc, uid, check, root = (ctx[k] for k in ('sql', 'rpc', 'uid', 'check', 'root'))
    migration = (root / 'supabase/migrations/202612220023_comments_and_holds.sql').read_text()
    sql(migration, error='Completed requests have unresolved legacy deficiencies')
    # Earlier fixtures intentionally exercised the old permissive completion rule.
    sql(f"update public.request_deficiencies set resolved_at=now(),resolved_by='{uid('registrar')}' where resolved_at is null and request_id in(select id from public.clearance_requests where completed_at is not null);")
    before = sql('select count(*) from public.request_deficiencies;')
    sql(migration)
    check(sql('select count(*) from public.request_holds;') == before, 'Migration preserves all existing deficiency IDs and rows')
    check(sql('select count(*) from public.request_comments;') == before, 'Legacy remarks backfilled once as comments')
    request = sql("select id from public.clearance_requests where student_id='CHOICES-001';")
    reference = sql(f"select reference_code from public.clearance_requests where id='{request}';")
    sql(f"update public.clearance_requests set status='in_progress',completed_at=null,completed_by=null,current_step_order=1 where id='{request}';")
    sql(f"update public.clearance_approvals set status=case when step_order=1 then 'pending' else 'not_reached' end,acted_at=null,acted_by=null where request_id='{request}';")
    def comment(actor='accountant', **extra):
        return rpc('add_request_comment',dict(p_request_id=request,p_body='PRIVATE NOTE') | extra,
                   role='authenticated',actor=uid(actor))
    for actor in ('saso','wrong-head','disabled','password-required'):
        rpc('add_request_comment',dict(p_request_id=request,p_body='PRIVATE NOTE'),role='authenticated',actor=uid(actor),error='unavailable')
    rpc('add_request_comment',dict(p_request_id=request,p_body='hi'),role='anon',error='permission denied')
    comment()
    args=dict(p_request_id=request,p_type_id='inc',p_body='PRIVATE HOLD',p_expected_status='in_progress',
              p_subject_code='PRIVATE SUBJECT',p_subject_title='PRIVATE TITLE',p_term_received='1st Semester 2026-2027',p_days_to_comply=3,p_requires_proof=True)
    rpc('add_request_hold', args | dict(p_subject_code=None),role='authenticated',actor=uid('accountant'),error='Subject code')
    item=rpc('add_request_hold',args,role='authenticated',actor=uid('accountant'))
    check(item['requires_proof'] and item['comment_id'] is not None, 'Hold links to one comment and records proof requirement')
    check(sql(f"select due_at-created_at=interval '72 hours' from public.request_holds where id='{item['id']}';") == 't', 'Deadline computed on server')
    for actor in ('admin','registrar','accountant'):
        sql('select * from public.request_holds;',role='authenticated',actor=uid(actor))
        sql('update public.request_holds set resolved_at=now();',role='authenticated',actor=uid(actor),error='permission denied')
    rpc('resolve_request_hold',dict(p_hold_id=item['id'],p_resolution_note='Done',p_expected_status='in_progress'),role='authenticated',actor=uid('alumni_coordinator'),error='Only the creator')
    rpc('resolve_request_deficiency',dict(p_deficiency_id=item['id'],p_remarks='Done',p_expected_status='in_progress'),role='authenticated',actor=uid('alumni_coordinator'),error='Only the creator')
    for step,actor in ((1,'accountant'),(2,'alumni_coordinator'),(3,'department_head')):
        ctx['sign'](request,step,'approve',actor=actor)
    check(sql(f"select status from public.clearance_requests where id='{request}';") == 'awaiting_final_confirmation', 'Every signatory can approve while hold stays open')
    ctx['complete'](request,error='Resolve every open hold')
    rpc('act_on_clearance_request',dict(p_request_id=request,p_action='confirm'),role='authenticated',actor=uid('registrar'),error='permission denied')
    sql(f"select public.act_on_clearance_request('{request}','confirm');",actor=uid('registrar'),error='Resolve every open hold')
    lookup=rpc('student_lookup_reference',dict(p_reference=reference,p_ip_hash='7'*64,p_device_hash='8'*64),role='service_role')['requests'][0]
    check(not lookup['qr_eligible'] and any(h['days_left']==3 for h in lookup['holds']), 'Student sees holds and days left; no QR eligibility')
    check(any(c['body']=='PRIVATE NOTE' for c in lookup['comments']), 'Student sees comments through existing reference lookup')
    for table in ('notification_log','in_app_notifications'):
        check(sql(f"select count(*) from public.{table} where body like '%PRIVATE%' or title like '%PRIVATE%';")=='0', 'Notification content excludes note and hold details')
    rpc('resolve_request_hold',dict(p_hold_id=item['id'],p_resolution_note=' ',p_expected_status='awaiting_final_confirmation'),role='authenticated',actor=uid('accountant'),error='resolution note')
    rpc('resolve_request_hold',dict(p_hold_id=item['id'],p_resolution_note='Verified proof',p_expected_status='awaiting_final_confirmation'),role='authenticated',actor=uid('accountant'))
    ctx['complete'](request)
    check(sql(f"select status from public.clearance_requests where id='{request}';")=='completed', 'Completion succeeds after resolution')
    comment('registrar')
    sql("insert into public.hold_types(code,name) values('new_type','New type');",role='authenticated',actor=uid('admin'))
    sql("insert into public.hold_types(code,name) values('bad_type','Bad');",role='authenticated',actor=uid('accountant'),error='row-level security')
    check(sql("select count(*) from pg_tables where schemaname in ('public','clearance_private') and not rowsecurity;")=='0', 'All tables retain RLS')
    sql('select * from public.request_comments;',role='anon',error='permission denied')
    other_step=sql(f"select id from public.clearance_approvals where request_id<>'{request}' limit 1;")
    rpc('add_request_comment',dict(p_request_id=request,p_body='Wrong step',p_step_id=other_step),role='authenticated',actor=uid('accountant'),error='another request')
    legacy=rpc('list_request_deficiencies',dict(p_request_id=request),role='authenticated',actor=uid('registrar'))
    check(any(h['id']==item['id'] for h in legacy['deficiencies']), 'Legacy list reads the same hold IDs')
    sql(f"update public.clearance_requests set status='awaiting_final_confirmation',completed_at=null,completed_by=null where id='{request}';")
    def racing(which):
        try:
            if which=='hold': return rpc('add_request_hold',args | dict(p_expected_status='awaiting_final_confirmation'),role='authenticated',actor=uid('accountant'))
            return ctx['complete'](request)
        except AssertionError as error:
            check(any(text in str(error) for text in ('read-only','status changed','Resolve every open hold')), 'Race loser rejected safely')
            return None
    with ThreadPoolExecutor(max_workers=2) as pool:
        results=list(pool.map(racing,['hold','complete']))
    check(sum(result is not None for result in results)==1, 'Concurrent hold creation and confirmation commit exactly one outcome')
    check(sql(f"select count(*) from public.clearance_requests r join public.request_holds h on h.request_id=r.id where r.id='{request}' and r.completed_at is not null and h.resolved_at is null;")=='0', 'No completed request with an open hold after race')
