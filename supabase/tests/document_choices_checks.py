"""Documents, purposes and consent integration checks in the throwaway database."""
import json
import uuid


def run(ctx):
    sql, rpc, check, root, uid = (ctx[k] for k in ('sql', 'rpc', 'check', 'root', 'uid'))
    sql((root / 'supabase/migrations/202612210020_documents_purpose_terms.sql').read_text())
    sql("update public.app_settings set value='\"any_verified\"' where key='student_email_policy';")
    admin = dict(role='authenticated', actor=uid('admin'))
    staff = dict(role='authenticated', actor=uid('accountant'))
    docs = json.loads(sql('select json_agg(id) from public.document_types;'))
    purpose = sql('select id from public.clearance_purposes where not requires_other_text limit 1;')
    other = sql('select id from public.clearance_purposes where requires_other_text;')
    check(sql('select count(*) from public.document_types;', role='anon') == '2', 'Active document options are public')
    check(sql('select count(*) from public.app_settings;', role='anon') == '2', 'Only consent settings are public')
    sql('select * from public.request_documents;', role='anon', error='permission denied')
    sql("insert into public.document_types(label) values('No');", **staff, error='row-level security')
    sql("insert into public.document_types(label,is_active) values('Hidden',false);", **admin)
    check(sql('select count(*) from public.document_types;', role='anon') == '2', 'Inactive document is hidden from anonymous reads')
    hidden = sql("select id from public.document_types where label='Hidden';")
    sql("insert into public.clearance_purposes(label,is_active) values('Hidden purpose',false);", **admin)
    hidden_purpose = sql("select id from public.clearance_purposes where label='Hidden purpose';")
    sql("insert into public.clearance_purposes(label) values('No');", **staff, error='row-level security')
    sql(f"update public.document_types set label='PRIVATE DOCUMENT' where id='{docs[0]}';", **admin)
    sql("update public.app_settings set value='{}' where key='consent_texts:v1';", **admin, error='new consent version')
    sql("insert into public.app_settings(key,value) values('consent_texts:bad','{}');", **admin, error='Both terms')
    sql("update public.app_settings set value='\"missing\"' where key='current_consent_version';", **admin, error='Publish')

    # Seed an already-verified token to isolate submission from the OTP tests above.
    token = uuid.uuid4().hex * 2
    sql(f"insert into public.student_email_verifications(id,email,purpose,code_hash,expires_at,verified_at,token_hash,token_expires_at,ip_hash) values(gen_random_uuid(),'choices@example.invalid','submit','{'a'*64}',now()+interval '10 minutes',now(),'{token}',now()+interval '30 minutes','{'a'*64}');")
    details = {k.removeprefix('p_'): v for k, v in ctx['submit']('CHOICES-001').items()}
    details.update(document_type_ids=docs, purpose_id=purpose, terms_version='v1', privacy_notice_version='v1')
    def submit(overrides=None, error=None):
        return rpc('submit_clearance_request', dict(p_verification_token_hash=token, p_details=json.dumps(details | (overrides or {}))), role='service_role', error=error)
    for overrides, error in [
        ({'document_type_ids': []}, 'document type'),
        ({'document_type_ids': [hidden]}, 'document type'),
        ({'document_type_ids': [None]}, 'document type'),
        ({'purpose_id': None}, 'purpose'),
        ({'purpose_id': hidden_purpose}, 'purpose'),
        ({'purpose_id': other, 'purpose_other_text': ' '}, 'other purpose'),
        ({'privacy_consent': False}, 'consent'),
        ({'terms_version': 'old'}, 'current terms'),
        ({'privacy_notice_version': 'old'}, 'current terms'),
    ]:
        submit(overrides, error)
    check(sql(f"select consumed_at is null from public.student_email_verifications where token_hash='{token}';") == 't', 'Validation failures roll back token consumption')
    check(sql("select count(*) from public.clearance_requests where student_id='CHOICES-001';") == '0', 'Invalid submissions leave no request or notification')
    result = submit({'purpose_id': other, 'purpose_other_text': ' PRIVATE PURPOSE ', 'document_type_ids': docs + docs})
    request = result['request_id']
    check(sql(f"select count(*) from public.request_documents where request_id='{request}';") == '2', 'Multiple selections saved once each')
    check(sql(f"select purpose_other_text from public.clearance_requests where id='{request}';") == 'PRIVATE PURPOSE', 'Other purpose is trimmed and saved')
    def lookup():
        return rpc('student_lookup_reference', dict(p_reference=result['reference_code'], p_ip_hash='1'*64, p_device_hash='2'*64), role='service_role')['requests'][0]
    view = lookup()
    check(len(view['documents']) == 2 and view['terms_version'] == 'v1' and view['consented_at'] is not None, 'Reference lookup returns choices and server-stamped consent')
    detail = rpc('get_executive_request_detail', dict(p_request_id=request), **admin)
    check(detail['documents'] == view['documents'] and detail['purpose_other_text'] == 'PRIVATE PURPOSE', 'Executive detail returns selected values')
    review = rpc('get_registrar_review_request', dict(p_request_id=request, p_expected_status='submitted'), role='authenticated', actor=uid('registrar'))
    check(review['documents'] == view['documents'], 'Registrar review returns selected values')
    check(sql(f"select count(*) from public.request_documents where request_id='{request}';", **staff) == '0', 'Unassigned signatory cannot read document choices')
    check(sql(f"select count(*) from public.request_documents where request_id='{request}';", **admin) == '2', 'Admin can read selected documents')
    sql(f"update public.document_types set label='Renamed',is_active=false where id='{docs[0]}';", **admin)
    check(lookup()['documents'] == view['documents'], 'Renaming/deactivation preserves historical document labels')
    sql("insert into public.app_settings(key,value) values('consent_texts:v2','{\"terms\":\"New terms\",\"privacy\":\"New privacy\"}');", **admin)
    sql("update public.app_settings set value='\"v2\"' where key='current_consent_version';", **admin)
    check(lookup()['terms_version'] == 'v1', 'Publishing new terms preserves earlier acceptance')
    ctx['registrar_reject'](request, 'submitted', remarks='Correct request')
    sql(f"update public.student_email_verifications set consumed_at=null where token_hash='{token}';")
    def resubmit(values, error=None):
        return rpc('resubmit_clearance_request', dict(p_verification_token_hash=token, p_request_id=request, p_details=json.dumps(details | values)), role='service_role', error=error)
    resubmit({}, 'current terms')
    resubmit(dict(terms_version='v2', privacy_notice_version='v2', document_type_ids=[docs[1]]))
    check(lookup()['terms_version'] == 'v2' and len(lookup()['documents']) == 1, 'Resubmission validates new consent and replaces selections')
    for table in ('notification_log', 'in_app_notifications'):
        check(sql(f"select count(*) from public.{table} n where to_jsonb(n)::text ~ 'PRIVATE PURPOSE|PRIVATE DOCUMENT|consent_texts|terms_version|purpose_other_text';") == '0', f'{table} excludes private purpose text')
    check(sql("select count(*) from pg_tables where schemaname in ('public','clearance_private') and not rowsecurity;") == '0', 'All tables still use RLS')

    sql((root / 'supabase/migrations/202612220021_publish_request_consent.sql').read_text())
    publication = dict(p_version='v3', p_terms='Non-transferable clearance and QR.',
                       p_privacy='Academic standing information.', p_expected_version='v2')
    rpc('publish_request_consent', publication, role='anon', error='permission denied')
    rpc('publish_request_consent', publication, **staff, error='active Admin')
    rpc('publish_request_consent', publication | {'p_privacy': ''}, **admin, error='both texts')
    check(sql("select count(*) from public.app_settings where key='consent_texts:v3';") == '0',
          'Failed publication leaves no partial consent version')
    rpc('publish_request_consent', publication, **admin)
    check(sql("select value #>> '{}' from public.app_settings where key='current_consent_version';") == 'v3',
          'Admin atomically publishes both texts and the current version')
    rpc('publish_request_consent', publication | {'p_version': 'v4'}, **admin, error='version changed')
    check(sql("select count(*) from public.app_settings where key='consent_texts:v4';") == '0',
          'Concurrent stale publication does not insert or activate another version')
    check(lookup()['terms_version'] == 'v2', 'Publishing through Setup preserves previous request consent')
