"""Registrar-only Release and PIN cooldown against an isolated synthetic DB."""
import json
from concurrent.futures import ThreadPoolExecutor


def run(ctx):
    sql, rpc, uid, check, root, q = [ctx[k] for k in ('sql', 'rpc', 'uid', 'check', 'root', 'quote')]
    sql((root/'supabase/migrations/202612310037_registrar_release_and_pin_diagnostics.sql').read_text())
    admin, registrar, delegate = uid('admin'), uid('registrar'), uid('librarian')
    sql(f"update public.profiles set is_active=true,must_change_password=false,sessions_revoked_at=null where id in ('{admin}','{registrar}','{delegate}');")
    sql("update public.app_settings set value='true' where key='approval_pin_required'; update public.app_settings set value='0' where key='approval_pin_grace_minutes';")
    request = sql("select id from public.clearance_requests where student_id='CHOICES-001';")
    reference = sql(f"select reference_code from public.clearance_requests where id='{request}';")
    # Reuse only a synthetic request; seed approved steps without replaying the
    # full signatory workflow (covered by the main suite).
    sql(f"""delete from public.releases where request_id='{request}';
      update public.clearance_requests set status='in_progress',current_step_order=1,
        completed_at=null,completed_by=null,rejection_stage=null,rejection_remarks=null where id='{request}';
      alter table public.clearance_approvals disable trigger approval_snapshot;
      update public.clearance_approvals set status='approved',acted_by='{registrar}',acted_at=now()
        where request_id='{request}';
      alter table public.clearance_approvals enable trigger approval_snapshot;
      update public.request_holds set resolved_at=now(),resolved_by='{registrar}',resolution_note='Synthetic test'
        where request_id='{request}' and resolved_at is null;
      update public.clearance_requests set status='awaiting_final_confirmation',current_step_order=null where id='{request}';""")

    def call(name, params, actor=registrar, error=None, session='release-test', recovery=False):
        claims = {'session_id': session, 'amr': [{'method': 'recovery' if recovery else 'password'}]}
        args = ','.join(k+'=>'+q(v) for k,v in params.items())
        raw = sql('set request.jwt.claims='+q(json.dumps(claims))+';'+f'select to_json(public.{name}({args}));',
                  role='authenticated', actor=actor, error=error)
        return json.loads(raw) if raw else None

    def issue(action='release', actor=registrar, error=None):
        return rpc('issue_approval_pin', dict(p_profile=actor,p_request=request,p_action=action,
                   p_code='123456',p_session='release-test'),role='service_role',error=error)

    def age():
        sql(f"update public.approval_pins set created_at=created_at-interval '61 seconds' where profile_id in ('{registrar}','{delegate}');")

    def qr(actor=registrar):
        return call('verify_qr', {'p_reference': reference}, actor)

    release = dict(p_request_id=request,p_claimant_name='Synthetic claimant',p_id_checked=True,p_pin='123456')
    age()
    issue(error='release_not_completed')
    issue('confirm')
    check(call('confirm_clearance_completion',dict(p_request_id=request,p_pin='123456'))['status']=='completed', 'Final Confirm uses its own PIN')
    check('error' in issue(), 'Reproduced: immediate Confirm then Release hits shared 60-second cooldown')
    age()
    check('id' in issue(), 'Release PIN issues after cooldown for a valid completed request')
    check(qr()['can_release'] and qr(admin)['valid'] and not qr(admin)['can_release'], 'Registrar can Release; Admin QR is valid and read-only')
    issue(actor=admin,error='unavailable')
    issue(actor=delegate,error='unavailable')
    call('release_clearance_request',release,admin,error='unavailable')
    call('release_clearance_request',release,delegate,error='unavailable')
    call('release_clearance_request',release,recovery=True,error='unavailable')
    sql("update public.app_settings set value='false' where key='approval_pin_required';")
    call('release_clearance_request',release,admin,error='unavailable')
    sql("update public.app_settings set value='true' where key='approval_pin_required';")
    check('error' in call('release_clearance_request', release,session='different-session'), 'PIN cannot move to another session')
    check('error' in call('release_clearance_request',release | {'p_pin':'999999'}), 'Wrong Release PIN does not release')
    check(sql(f"select count(*) from public.releases where request_id='{request}';")=='0', 'Denied release attempts have no side effects')
    delegation_params = dict(p_position_id=None,p_delegator_profile_id=registrar,
       p_delegate_profile_id=delegate,p_starts_at=sql("select now()-interval '1 minute';"),
       p_ends_at=sql("select now()+interval '1 hour';"))
    # create_delegation returns UUID, so use the generic JSON-wrapped RPC helper.
    rpc('create_delegation',delegation_params,role='authenticated',actor=registrar,error='unavailable')
    rpc('create_delegation',delegation_params | {'p_delegate_profile_id':admin},role='authenticated',actor=admin,error='active Registrar')
    delegated = rpc('create_delegation',delegation_params,role='authenticated',actor=admin)
    check(call('can_release_clearances',{},delegate) and qr(delegate)['can_release'], 'Active Registrar delegate can verify QR and release')
    claim_file, ordinary_file = uid('release-claim-file'), uid('release-ordinary-file')
    for item in (claim_file,ordinary_file):
        sql(f"insert into public.request_attachments(id,request_id,uploader_kind,file_path,original_name,size,state) values('{item}','{request}','student','{request}/{item}.pdf','synthetic.pdf',20,'ready');")
    sql(f"insert into public.completed_comments(request_id,comment,attachment_path) values('{request}','Synthetic representative','{request}/{claim_file}.pdf');")
    check(call('attachment_staff_path',{'p_attachment_id':claim_file},delegate)['id']==claim_file, 'Registrar delegate can inspect the claim authorization attachment')
    call('attachment_staff_path',{'p_attachment_id':ordinary_file},delegate,error='unavailable')
    check(issue(actor=delegate)['email']==sql(f"select email from public.profiles where id='{delegate}';"), 'Delegate receives own PIN')
    sql(f"update public.delegations set ends_at=now()-interval '1 second' where id='{delegated}';")
    call('release_clearance_request',release,delegate,error='unavailable')
    call('attachment_staff_path',{'p_attachment_id':claim_file},delegate,error='unavailable')
    sql(f"update public.delegations set ends_at=now()+interval '1 hour' where id='{delegated}';")
    call('revoke_delegation',{'p_delegation_id':delegated},admin)
    call('release_clearance_request',release,delegate,error='unavailable')
    check(not call('can_release_clearances',{},delegate), 'Revocation takes effect before PIN redemption')
    delegated = rpc('create_delegation',delegation_params,role='authenticated',actor=admin)
    sql(f"update public.delegations set starts_at=now()+interval '5 minutes' where id='{delegated}';")
    check(not call('can_release_clearances',{},delegate), 'Future delegation grants no release authority')
    sql(f"update public.delegations set starts_at=now()-interval '1 minute' where id='{delegated}';")
    sql(f"update public.profiles set is_active=false where id='{registrar}';")
    check(not call('can_release_clearances',{},delegate), 'Inactive Registrar invalidates coverage')
    sql(f"update public.profiles set is_active=true where id='{registrar}';")
    delegated = rpc('create_delegation',delegation_params,role='authenticated',actor=admin)
    age()
    issue(actor=delegate)
    # Recheck expiry and five-attempt limits without changing policy.
    sql(f"update public.approval_pins set expires_at=now()-interval '1 second' where profile_id='{delegate}';")
    check('error' in call('release_clearance_request',release,delegate), 'Expired PIN rejected')
    age(); issue(actor=delegate)
    for _ in range(5):
        check('error' in call('release_clearance_request',release | {'p_pin':'999999'},delegate), 'Wrong PIN rejected and counted')
    check('error' in call('release_clearance_request',release,delegate), 'Correct PIN cannot bypass five failed attempts')
    age(); issue(actor=delegate)
    def release_once(_):
        try:
            return call('release_clearance_request',release,delegate)
        except AssertionError as failure:
            if 'Action unavailable' not in str(failure): raise
            return None
    with ThreadPoolExecutor(max_workers=2) as pool:
        results=list(pool.map(release_once,range(2)))
    check(sum(r is not None for r in results)==1, 'Concurrent Release records exactly one claim')
    check(qr(admin)['released'] and not qr(admin)['can_release'], 'Admin can still read Already released')
    issue(actor=delegate,error='unavailable')
    check(sql(f"select acted_for_profile_id='{registrar}' and acted_for_position='Registrar' and actor_id='{delegate}' from public.audit_log where request_id='{request}' and action='released' order by occurred_at desc limit 1;")=='t', 'Release audit preserves delegate and represented Registrar')
    sql("insert into public.approval_pin_diagnostics(stage,provider,reason,action) values('email','smtp','smtp_authentication_failed','release');",role='service_role')
    for actor in (registrar,delegate):
        check(sql('select count(*) from public.approval_pin_diagnostics;',role='authenticated',actor=actor)=='0', 'PIN diagnostic details are hidden from non-Admin')
    check(sql('select count(*) from public.approval_pin_diagnostics;',role='authenticated',actor=admin)=='1', 'Admin can read the actual PIN failure reason')
    check(sql("set request.jwt.claims='"+json.dumps({'amr':[{'method':'recovery'}]})+"'; select count(*) from public.approval_pin_diagnostics;",role='authenticated',actor=admin)=='0', 'Recovery-only Admin cannot read diagnostics')
    sql('select * from public.approval_pin_diagnostics;',role='anon',error='permission denied')
    sql("insert into public.approval_pin_diagnostics(stage,provider,reason) values('email','smtp','fake');",role='authenticated',actor=admin,error='permission denied')
    check(sql("select count(*) from pg_tables where schemaname in ('public','clearance_private') and not rowsecurity;")=='0', 'All tables retain RLS')
