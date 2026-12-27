"""Final-schema acceptance tests. Uses synthetic identities and Storage metadata.

This exercises actual PostgreSQL RLS/RPCs, not email delivery, GoTrue, Storage
bytes or a browser. The companion panel script covers those deployment checks.
"""
import json
import uuid
from concurrent.futures import ThreadPoolExecutor


def run(ctx):
    sql, rpc, uid, check, root, q = (ctx[k] for k in ('sql', 'rpc', 'uid', 'check', 'root', 'quote'))
    recovery = "set request.jwt.claims='{\"amr\":[{\"method\":\"recovery\"}]}';"
    # Reproduce the settings-policy defect on 029 without keeping its change.
    before = sql(recovery + "begin; update public.app_settings set value='false' where key='approval_pin_required' returning key; rollback;",
                 role='authenticated', actor=uid('admin'))
    check(before == 'approval_pin_required', 'Reproduced: recovery Admin could directly edit the PIN setting before 030')
    for file in ('202612260030_audit_security.sql', '202612260031_delegation_notifications.sql',
                 '202612260032_void_requests.sql'):
        sql((root / 'supabase/migrations' / file).read_text(encoding='utf-8'))
        check(True, f'Audit migration applies: {file}')
    for method in ('recovery', 'invite'):
        claims = 'set request.jwt.claims=' + q(json.dumps({'amr': [{'method': method}]})) + ';'
        check(sql(claims + "update public.app_settings set value='false' where key='approval_pin_required' returning key;",
                  role='authenticated', actor=uid('admin')) == '', f'{method} session cannot change PIN settings directly')
        sql(claims + "insert into public.app_settings(key,value) values('unapproved','true');",
            role='authenticated', actor=uid('admin'), error='row-level security')

    # Fresh final-schema fixtures avoid relying on state left by earlier phases.
    sql("update public.profiles set is_active=false where role='staff';")
    sql("update public.app_settings set value='true' where key in ('approval_pin_required','show_approver_names_to_students');")
    sql("update public.app_settings set value='0' where key='approval_pin_grace_minutes';")
    sql("update public.app_settings set value='\"any_verified\"' where key='student_email_policy';")
    sql("update public.app_settings set value='false' where key='allow_self_delegation';")
    dept, program, dest, term = [uid('audit/' + k) for k in ('dept', 'program', 'destination', 'term')]
    sql(f"insert into public.departments(id,code,name) values('{dept}','AUDIT','Audit Department');")
    sql(f"insert into public.programs(id,department_id,code,name) values('{program}','{dept}','AUDIT-A','Audit Program'),('{dest}','{dept}','AUDIT-B','Audit Destination');")
    sql(f"insert into public.academic_terms(id,code,name,starts_on,ends_on,accepts_requests) values('{term}','AUDIT','Audit Term','2026-01-01','2026-12-31',true);")
    positions = json.loads(sql('select json_object_agg(code,id) from public.positions;'))
    for office, position in positions.items():
        actor = uid('audit/' + office)
        sql(f"insert into auth.users values('{actor}');")
        sql(f"insert into public.profiles(id,full_name,email,role,position_id,department_id,is_active,must_change_password) values('{actor}','Audit {office}','audit-{office}@evsu.edu.ph','staff','{position}','{dept}',true,false);")
    staff = lambda office: uid('audit/' + office)
    doc = sql("insert into public.document_types(label) values('Audit document') returning id;")
    purpose = sql("insert into public.clearance_purposes(label) values('Audit purpose') returning id;")
    version = sql("select value #>> '{}' from public.app_settings where key='current_consent_version';")
    reason = sql("select id from public.reasons where code='financial';")
    session = 'audit-password-session'
    lookup_ip, lookup_device = uuid.uuid4().hex * 2, uuid.uuid4().hex * 2
    upload_ip, upload_device = uuid.uuid4().hex * 2, uuid.uuid4().hex * 2

    def authenticated(name, params, actor='registrar', error=None, claims=None):
        actor_id = uid(actor) if actor in ('registrar', 'admin') else staff(actor)
        payload = claims or {'session_id': session, 'amr': [{'method': 'password'}]}
        call = ','.join(k + '=>' + q(v) for k, v in params.items())
        raw = sql('set request.jwt.claims=' + q(json.dumps(payload)) + ';' +
                  f'select to_json(public.{name}({call}));', role='authenticated', actor=actor_id, error=error)
        return json.loads(raw) if raw else None

    def token(email, purpose='submit'):
        challenge = str(uuid.uuid4())
        hashed = uuid.uuid4().hex * 2
        ip = uuid.uuid4().hex * 2
        reserved = rpc('student_reserve_otp', dict(p_id=challenge, p_email=email, p_purpose=purpose,
                       p_code_hash='a'*64, p_ip_hash=ip), role='service_role')
        check(reserved.get('accepted'), 'Email challenge reserved under final schema')
        verified = rpc('student_verify_otp', dict(p_id=challenge, p_email=email, p_purpose=purpose,
                       p_code_hash='a'*64, p_token_hash=hashed, p_ip_hash=ip), role='service_role')
        check(verified['accepted'], 'Email code check creates a verification token')
        return hashed

    def create(label, kind='alumni', category=None):
        email = label.lower() + '@example.invalid'
        details = dict(student_id=label, student_name='Synthetic Student', program_id=program,
                       academic_term_id=term, student_type_code=kind, undergraduate_category=category,
                       privacy_consent=True, privacy_notice_version=version, terms_version=version,
                       document_type_ids=[doc], purpose_id=purpose,
                       email='unverified@attacker.invalid')
        if category in ('shiftee', 'transferee'):
            details['reason_id'] = reason
        if category == 'shiftee':
            details['destination_program_id'] = dest
        credential = token(email)
        result = rpc('submit_clearance_request', dict(p_verification_token_hash=credential,
                     p_details=json.dumps(details)), role='service_role')
        check(sql(f"select email from public.clearance_requests where id='{result['request_id']}';") == email,
              'Submission uses the verified email, ignoring caller-supplied email')
        rpc('submit_clearance_request', dict(p_verification_token_hash=credential, p_details=json.dumps(details)),
            role='service_role', error='Verify your email again')
        return result | dict(email=email, details=details)

    def lookup(item):
        return rpc('student_lookup_reference', dict(p_reference=item['reference_code'].lower(),
                   p_ip_hash=lookup_ip, p_device_hash=lookup_device), role='service_role')['requests'][0]

    def issue(item, actor, action):
        actor_id = uid(actor) if actor in ('registrar', 'admin') else staff(actor)
        # Advance only this synthetic account's last-send timestamp, avoiding a
        # minute of wall-clock waiting per action. Expiry/attempts remain intact.
        sql(f"update public.approval_pins set created_at=created_at-interval '61 seconds' where profile_id='{actor_id}';")
        result = rpc('issue_approval_pin', dict(p_profile=actor_id, p_request=item['request_id'],
                     p_action=action, p_code='123456', p_session=session), role='service_role')
        check('id' in result, f'{actor} can receive a PIN for authorized {action}')
        return result

    def act(item, action, actor='registrar', step=None, pin='123456', error=None, remarks=None):
        params = dict(p_request_id=item['request_id'])
        if action in ('verify', 'reject') and step is None:
            name = 'review_submitted_clearance_request'
            params |= dict(p_action=action, p_remarks=remarks, p_pin=pin)
        elif action in ('approve', 'reject'):
            name = 'review_signatory_clearance_request'
            params |= dict(p_step_order=step, p_action=action, p_remarks=remarks, p_pin=pin)
        elif action == 'confirm':
            name = 'confirm_clearance_completion'
            params['p_pin'] = pin
        else:
            name = 'release_clearance_request'
            params |= dict(p_claimant_name='Synthetic Claimant', p_id_checked=True, p_note='Checked at counter', p_pin=pin)
        return authenticated(name, params, actor, error)

    def steps(item):
        return json.loads(sql(f"select json_agg(json_build_object('step',a.step_order,'office',p.code) order by a.step_order) from public.clearance_approvals a join public.positions p on p.id=a.position_id where a.request_id='{item['request_id']}';"))

    def upload(item):
        params = dict(p_reference=item['reference_code'], p_ip_hash=upload_ip, p_device_hash=upload_device,
                      p_action='reserve', p_name='synthetic-receipt.pdf', p_size=100, p_extension='pdf')
        reserved = rpc('attachment_student', params, role='service_role')
        check('file_path' in reserved, 'Student reference authorizes a proof reservation')
        sql(f"insert into storage.objects(bucket_id,name) values('request-attachments','{reserved['file_path']}');")
        check(rpc('attachment_finalize', dict(p_id=reserved['id']), role='service_role'),
              'Proof becomes visible only after Storage metadata exists')
        return reserved

    def void(item, actor='admin', expected=None, error=None):
        state = json.loads(sql(f"select json_build_object('status',status,'updated_at',updated_at) from public.clearance_requests where id='{item['request_id']}';"))
        return authenticated('void_clearance_request', dict(p_request_id=item['request_id'],
                             p_reason='Synthetic duplicate', p_expected_status=state['status'],
                             p_expected_updated_at=expected or state['updated_at']), actor, error)

    # Full sequences use every saved step, including Department Head's scope.
    for label, kind, category, count in (
        ('AUDIT-GRAD', 'graduating', None, 8), ('AUDIT-ALUM', 'alumni', None, 3),
        ('AUDIT-SHIFT', 'undergraduate', 'shiftee', 6),
        ('AUDIT-TRANSFER', 'undergraduate', 'transferee', 6),
        ('AUDIT-RETURN', 'undergraduate', 'returnee', 6),
    ):
        item = create(label, kind, category)
        check(lookup(item)['status'] == 'submitted', f'{label}: reference lookup shows submitted')
        check('error' in act(item, 'verify', pin=None), 'Verification cannot bypass PIN')
        issue(item, 'registrar', 'verify')
        check(act(item, 'verify')['status'] == 'in_progress', f'{label}: Registrar verifies with PIN')
        saved_steps = steps(item)
        check(len(saved_steps) == count, f'{label}: database supplies {count} configured steps')
        first = saved_steps[0]
        hold = authenticated('add_request_hold', dict(p_request_id=item['request_id'], p_type_id='unpaid_balance',
                             p_body='Synthetic balance to settle', p_expected_status='in_progress',
                             p_days_to_comply=7, p_requires_proof=True), first['office'])
        proof = upload(item)
        check(any(h['id'] == hold['id'] for h in lookup(item)['holds']), 'Student sees the open hold and proof requirement')
        authenticated('attachment_staff_path', dict(p_attachment_id=proof['id']), first['office'])
        for entry in saved_steps:
            office, step = entry['office'], entry['step']
            authenticated('add_request_comment', dict(p_request_id=item['request_id'], p_body='Synthetic office note'), office)
            check('error' in act(item, 'approve', office, step, pin=None), 'Each signatory needs its own approval PIN')
            issue(item, office, 'approve')
            check('error' in act(item, 'approve', office, step, pin='000000'), 'Incorrect PIN cannot advance the step')
            result = act(item, 'approve', office, step)
            check('error' not in result, f'{label}: {office} approves in order')
        act(item, 'confirm', error='Resolve every open hold')
        check(not lookup(item)['qr_eligible'], 'Open hold blocks QR after every signatory approves')
        authenticated('resolve_request_hold', dict(p_hold_id=hold['id'], p_resolution_note='Synthetic proof checked',
                      p_expected_status='awaiting_final_confirmation'), 'admin')
        issue(item, 'registrar', 'confirm')
        check(act(item, 'confirm')['status'] == 'completed', f'{label}: final confirmation completes clearance')
        data = lookup(item)
        check(data['qr_eligible'] and data['qr_content'] == item['reference_code'], 'QR encodes the reference only')
        qr = authenticated('verify_qr', dict(p_reference=item['reference_code']))
        check(qr['valid'] and qr['can_release'] and len(qr['approvers']) == count, 'Authorized QR lookup returns saved approvers')
        authenticated('verify_qr', dict(p_reference=item['reference_code']), first['office'], error='unavailable')
        check('error' in act(item, 'release', pin=None), 'Release cannot bypass its PIN')
        issue(item, 'registrar', 'release')
        with ThreadPoolExecutor(max_workers=2) as pool:
            def release_once(_):
                try:
                    return act(item, 'release').get('status') == 'released'
                except AssertionError as error:
                    if 'Action unavailable' not in str(error):
                        raise
                    return False
            released = list(pool.map(release_once, range(2)))
        check(sum(released) == 1, 'Concurrent release records one claim only')
        qr = authenticated('verify_qr', dict(p_reference=item['reference_code']))
        check(qr['valid'] and qr['released'] and not qr['can_release'], 'Used QR shows already released')
        if category == 'shiftee':
            count_before = int(sql(f"select shiftees from public.analytics_terms where academic_term_id='{term}';", role='authenticated', actor=uid('admin')))
            void(item)
            check(int(sql(f"select shiftees from public.analytics_terms where academic_term_id='{term}';", role='authenticated', actor=uid('admin'))) == count_before-1,
                  'Voided released request is excluded from analytics')
            voided_qr = authenticated('verify_qr', dict(p_reference=item['reference_code']))
            check(not voided_qr['valid'] and voided_qr['status']=='voided', 'Voiding invalidates an issued QR even after release')
            check(lookup(item)['status']=='voided' and not lookup(item)['qr_eligible'], 'Student sees voided status and no QR')

    # Rejection/resubmission at all three stages, using a new email check each time.
    for stage in ('verification', 'signatory', 'final_confirmation'):
        item = create('AUDIT-REJECT-' + stage.upper())
        if stage != 'verification':
            issue(item, 'registrar', 'verify'); act(item, 'verify')
        saved_steps = steps(item)
        if stage == 'signatory':
            first = saved_steps[0]
            issue(item, first['office'], 'approve'); act(item, 'approve', first['office'], first['step'])
            rejected = saved_steps[1]
            act(item, 'reject', rejected['office'], rejected['step'], pin=None, remarks='Synthetic correction')
        elif stage == 'final_confirmation':
            for entry in saved_steps:
                issue(item, entry['office'], 'approve'); act(item, 'approve', entry['office'], entry['step'])
            authenticated('reject_reviewed_clearance_request', dict(p_request_id=item['request_id'],
                          p_expected_status='awaiting_final_confirmation', p_expected_step=None, p_remarks='Synthetic correction'))
        else:
            act(item, 'reject', pin=None, remarks='Synthetic correction')
        check(lookup(item)['status']=='rejected', f'{stage}: rejection is visible to student')
        sql(f"update public.student_email_verifications set created_at=created_at-interval '61 seconds' where email={q(item['email'])};")
        result = rpc('resubmit_clearance_request', dict(p_request_id=item['request_id'],
                     p_verification_token_hash=token(item['email']), p_details=json.dumps(item['details'])), role='service_role')
        expected = dict(verification='submitted', signatory='in_progress', final_confirmation='awaiting_final_confirmation')[stage]
        check(result['status']==expected, f'{stage}: verified resubmission resumes only the rejected stage')
        if stage == 'signatory':
            check(sql(f"select status from public.clearance_approvals where request_id='{item['request_id']}' and step_order=1;")=='approved', 'Earlier approval survives resubmission')
            check(sql(f"select approver_name is null and acted_for_name is null from public.clearance_approvals where request_id='{item['request_id']}' and step_order=2;")=='t', 'Pending step has no stale rejected approver snapshot')

    # Delegation and deactivation are rechecked after PIN issuance.
    item = create('AUDIT-DELEGATE')
    owner, delegate = 'accountant', 'librarian'
    delegation = dict(p_position_id=positions[owner], p_delegator_profile_id=staff(owner),
                      p_delegate_profile_id=staff(delegate), p_starts_at=sql("select now()-interval '1 minute';"),
                      p_ends_at=sql("select now()+interval '1 hour';"))
    authenticated('create_delegation', delegation, owner, error='unavailable')
    # UUID-returning RPC uses raw SQL rather than JSON parser.
    def delegate_create():
        delegation['p_starts_at'] = sql('select clock_timestamp();')
        args = ','.join(k+'=>'+q(v) for k,v in delegation.items())
        return sql(f'select public.create_delegation({args});', role='authenticated', actor=uid('admin'))
    delegated = delegate_create()
    issue(item, 'registrar', 'verify'); act(item, 'verify')
    check(sql(f"select count(*) from public.in_app_notifications where request_id='{item['request_id']}' and recipient_profile_id='{staff(delegate)}' and type='step_reached';")=='1', 'Delegate receives step-reached bell notification')
    check(rpc('has_pending_clearance', dict(p_profile_id=staff(delegate)), role='service_role'), 'Reminder delivery recognizes delegated pending work')
    proof = upload(item)
    check(sql(f"select count(*) from public.in_app_notifications where request_id='{item['request_id']}' and recipient_profile_id='{staff(delegate)}' and type='student_proof_uploaded';")=='1', 'Delegate receives student proof notification')
    issue(item, delegate, 'approve')
    sql(f"select public.revoke_delegation('{delegated}');", role='authenticated', actor=uid('admin'))
    act(item, 'approve', delegate, 1, error='unavailable')
    delegated = delegate_create()
    issue(item, delegate, 'approve')
    sql(f"update public.delegations set starts_at=clock_timestamp()-interval '2 minutes', ends_at=clock_timestamp()-interval '1 second' where id='{delegated}';")
    act(item, 'approve', delegate, 1, error='unavailable')
    delegated = delegate_create()
    issue(item, delegate, 'approve')
    sql(f"update public.profiles set is_active=false where id='{staff(delegate)}';")
    act(item, 'approve', delegate, 1, error='unavailable')
    check(sql(f"select count(*) from public.clearance_requests;", role='authenticated', actor=staff(delegate))=='0', 'Deactivated staff loses all request reads with an existing session')
    check(sql(f"select count(*) from public.request_attachments;", role='authenticated', actor=staff(delegate))=='0', 'Deactivated staff loses proof metadata reads')
    sql(f"update public.profiles set is_active=true where id='{staff(delegate)}';")
    act(item, 'approve', delegate, 1, error='unavailable')
    check(True, 'Reactivation does not revive a revoked delegation')
    delegated = delegate_create()
    issue(item, delegate, 'approve')
    act(item, 'approve', delegate, 1)
    check(sql(f"select acted_for_profile_id from public.clearance_approvals where request_id='{item['request_id']}' and step_order=1;")==staff(owner), 'Delegate approval records the original office holder')

    # Void privilege, stale screen, PIN invalidation and duplicate-student release.
    item = create('AUDIT-VOID')
    # Legacy data stays nullable in storage, but is unnecessary in client payloads.
    sql(f"update public.clearance_requests set birthdate='2000-01-01' where id='{item['request_id']}';")
    detail = authenticated('get_executive_request_detail', dict(p_request_id=item['request_id']), 'admin')
    check('birthdate' not in detail and detail['updated_at'] is not None,
          'Executive detail omits legacy birthdate and supplies the void concurrency timestamp')
    detail = authenticated('get_registrar_review_request', dict(p_request_id=item['request_id'], p_expected_status='submitted'))
    check('birthdate' not in detail, 'Registrar review omits legacy birthdate')
    check(authenticated('approval_pin_required', dict(p_request_id=item['request_id'], p_action='verify')),
          'PIN policy preflight requires a code by default')
    sql("update public.app_settings set value='false' where key='approval_pin_required';")
    check(not authenticated('approval_pin_required', dict(p_request_id=item['request_id'], p_action='verify')),
          'PIN policy preflight honors explicit Admin exemption')
    authenticated('approval_pin_required', dict(p_request_id=item['request_id'], p_action='verify'), owner,
                  error='unavailable')
    authenticated('approval_pin_required', dict(p_request_id=item['request_id'], p_action='verify'),
                  claims={'amr':[{'method':'recovery'}]}, error='unavailable')
    sql("update public.app_settings set value='true' where key='approval_pin_required';")
    issue(item, 'registrar', 'verify')
    void(item, actor=owner, error='Admin or Registrar')
    void(item, expected='2000-01-01T00:00:00Z', error='changed')
    void(item, actor='registrar')
    detail = authenticated('get_executive_request_detail', dict(p_request_id=item['request_id']), 'admin')
    check(detail['status']=='voided' and detail['void_reason']=='Synthetic duplicate',
          'Executive archive can reopen the voided request and its reason')
    act(item, 'verify', error='unavailable')
    void(item, error='changed')
    check(sql(f"select count(*) from public.audit_log where request_id='{item['request_id']}' and action='voided';")=='1', 'Void is audited once and preserves the request')
    authenticated('add_request_comment', dict(p_request_id=item['request_id'], p_body='No mutation after void'), error='read-only')
    sql(f"update public.student_email_verifications set created_at=created_at-interval '61 seconds' where email={q(item['email'])};")
    replacement = create('AUDIT-VOID')
    check(replacement['request_id']!=item['request_id'], 'Voided request no longer blocks a new request in the same term')
    for role in ('anon', 'authenticated'):
        rpc('void_clearance_request', dict(p_request_id=item['request_id'], p_reason='No',
            p_expected_status='submitted', p_expected_updated_at='2026-01-01'), role=role,
            error='permission denied' if role=='anon' else 'Admin or Registrar')

    # Broad Storage policies must never make the protected buckets public.
    photo = staff(owner)+'/123.jpg'
    sql(f"insert into storage.objects(bucket_id,name) values('staff-photos','{photo}');")
    sql("create policy audit_broad_read on storage.objects for select to anon,authenticated using(true);")
    check(sql("select count(*) from storage.objects where bucket_id in ('staff-photos','request-attachments');", role='anon')=='0', 'Broad Storage read cannot expose photos or request proofs anonymously')
    check(sql(f"select count(*) from storage.objects where name='{photo}';", role='authenticated', actor=staff('saso'))=='0', 'Broad Storage read cannot expose another staff photo')
    sql('drop policy audit_broad_read on storage.objects;')
    check(sql("select count(*) from pg_tables where schemaname in ('public','clearance_private') and not rowsecurity;")=='0', 'Every final application table has RLS')
    check(sql("select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='clearance_private' and p.prosecdef and has_function_privilege('anon',p.oid,'EXECUTE');")=='0', 'Anonymous clients cannot execute private definer functions')
