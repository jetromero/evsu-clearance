"""Attachment SQL/RLS/concurrency checks. Storage/cron HTTP are local stubs."""
import json
from concurrent.futures import ThreadPoolExecutor


def run(ctx):
    sql, check, root, uid = (ctx[k] for k in ('sql', 'check', 'root', 'uid'))
    def rpc(name, params, **kwargs):
        if name in ('attachment_finalize', 'attachment_deleted', 'attachment_rate_limit'):
            call = ', '.join(f'{key} => {ctx["quote"](value)}' for key, value in params.items())
            value = sql(f'select to_jsonb(public.{name}({call}));', **kwargs)
            return json.loads(value) if value else None
        return ctx['rpc'](name, params, **kwargs)
    migration = (root / 'supabase/migrations/202612220022_request_attachments.sql').read_text()
    for extension in ('create extension if not exists pg_cron;',
                      'create extension if not exists pg_net with schema extensions;'):
        migration = migration.replace(extension, '')
    sql(migration)
    request = sql("select id from public.clearance_requests where student_id='CHOICES-001';")
    reference = sql(f"select reference_code from public.clearance_requests where id='{request}';")
    base = dict(p_reference=reference, p_ip_hash='a'*64, p_device_hash='b'*64)
    def student(action, **kwargs):
        return rpc('attachment_student', base | dict(p_action=action) | kwargs, role='service_role')
    def reserve(**kwargs):
        return student('reserve', **(dict(p_name='PRIVATE-proof.pdf', p_size=20, p_extension='pdf') | kwargs))
    def finish(item):
        sql(f"insert into storage.objects(bucket_id,name) values('request-attachments','{item['file_path']}');")
        return rpc('attachment_finalize', dict(p_id=item['id']), role='service_role')

    check(sql("select public::text||':'||file_size_limit from storage.buckets where id='request-attachments';") == 'false:5242880', 'Attachment bucket is private and capped at 5 MB')
    for name, params in [('attachment_student', base | dict(p_action='list')),
                         ('attachment_rate_limit', dict(p_ip_hash='c'*64)),
                         ('attachment_finalize', dict(p_id=uid('missing'))),
                         ('attachment_deleted', dict(p_id=uid('missing'))),
                         ('attachment_cleanup_batch', {})]:
        for role in ('anon', 'authenticated'):
            rpc(name, params, role=role, error='permission denied')
    sql('select * from public.request_attachments;', role='anon', error='permission denied')
    sql('insert into public.request_attachments default values;', role='authenticated', actor=uid('admin'), error='permission denied')
    # Notify an open hold's signatory even before their turn.
    rpc('add_request_deficiency', dict(p_request_id=request, p_type='unpaid_balance',
        p_remarks='PRIVATE HOLD', p_description='PRIVATE HOLD', p_expected_status='submitted'),
        role='authenticated', actor=uid('accountant'))
    item = reserve()
    check(student('list')['files'] == [], 'Pending uploads are not exposed')
    check(not rpc('attachment_finalize', dict(p_id=item['id']), role='service_role'), 'Cannot finalize without a stored object')
    check(finish(item), 'Stored object becomes a visible attachment')
    check(rpc('attachment_finalize', dict(p_id=item['id']), role='service_role'), 'Finalize retry is idempotent')
    check(len(student('list')['files']) == 1, 'Student can list their uploaded file')
    for actor in ('accountant','admin','registrar'):
        result = rpc('attachment_staff_path', dict(p_attachment_id=item['id']), role='authenticated', actor=uid(actor))
        check(result['file_path'] == item['file_path'], f'{actor} can request attachment access')
    for actor in ('saso','wrong-head','disabled','password-required'):
        rpc('attachment_staff_path', dict(p_attachment_id=item['id']), role='authenticated', actor=uid(actor), error='unavailable')
        check(sql('select count(*) from public.request_attachments;', role='authenticated', actor=uid(actor)) == '0', f'{actor} cannot read attachment metadata')
    sql("set request.jwt.claims='{\"amr\":[{\"method\":\"recovery\"}]}';"
        f"select public.attachment_staff_path('{item['id']}');", role='authenticated', actor=uid('admin'), error='unavailable')
    rpc('attachment_staff_path', dict(p_attachment_id=item['id']), role='anon', error='permission denied')
    # Even an accidental broad permissive Storage policy cannot expose files.
    sql('create policy attachment_test_broad on storage.objects for all to anon,authenticated using(true) with check(true);')
    for role in ('anon','authenticated'):
        check(sql("select count(*) from storage.objects where bucket_id='request-attachments';", role=role, actor=uid('admin')) == '0', 'Direct Storage read blocked')
        sql(f"insert into storage.objects(bucket_id,name) values('request-attachments','evil');", role=role, actor=uid('admin'), error='row-level security')
        sql("delete from storage.objects where bucket_id='request-attachments';", role=role, actor=uid('admin'))
    check(sql("select count(*) from storage.objects where bucket_id='request-attachments';") == '1', 'Direct Storage delete blocked')
    sql('drop policy attachment_test_broad on storage.objects;')
    check(sql(f"select count(*) from public.in_app_notifications where event_key='attachment:{item['id']}';") == '1', 'One hold-owner bell notice, even after finalize retry')
    check(sql(f"select count(*) from public.notification_log where deduplication_key like 'attachment:{item['id']}:%' and channel='email';") == '1', 'One generic email queued')
    check(sql(f"select count(*) from public.notification_log where deduplication_key like 'attachment:%' and (body<>'A student uploaded a proof. Open the system to view it' or channel<>'email');") == '0', 'No file names, hold details, or new push messages')
    # Another valid reference cannot act on this attachment.
    other = sql(f"select reference_code from public.clearance_requests where id<>'{request}' and length(reference_code)=19 limit 1;")
    check(student('view', p_reference=other, p_attachment_id=item['id']) == {}, 'Cross-request view rejected')
    check(student('remove', p_reference=other, p_attachment_id=item['id']) == {}, 'Cross-request delete rejected')
    check(student('view', p_reference=reference.lower(), p_attachment_id=item['id'])['id'] == item['id'], 'Reference authorization is case insensitive')
    # Requests with current signatory + open hold must deduplicate that recipient.
    sql(f"update public.clearance_requests set status='in_progress', current_step_order=1, registrar_verified_at=now(), registrar_verified_by='{uid('registrar')}' where id='{request}';")
    current = reserve()
    check(finish(current), 'Upload at a signatory step succeeds')
    check(sql(f"select count(*) from public.in_app_notifications where event_key='attachment:{current['id']}';") == '1', 'Current office and hold owner receive one notification')
    with ThreadPoolExecutor(max_workers=12) as pool:
        reservations = list(pool.map(lambda _: reserve(), range(12)))
    check(sum('id' in entry for entry in reservations) == 8, 'Concurrent reservations stop at exactly 10 total files')
    check('error' in reserve(), 'Eleventh upload rejected')
    removal = student('remove', p_attachment_id=item['id'])
    check(removal['id'] == item['id'] and len(student('list')['files']) == 1, 'Deletion hides file before Storage call')
    check(any(row['id'] == item['id'] for row in rpc('attachment_cleanup_batch', {}, role='service_role')), 'Failed deletion stays queued for worker')
    sql(f"delete from storage.objects where name='{item['file_path']}';")  # emulates Storage API success
    check(rpc('attachment_deleted', dict(p_id=item['id']), role='service_role'), 'Storage removal acknowledged')
    check(rpc('attachment_deleted', dict(p_id=item['id']), role='service_role'), 'Repeated removal acknowledgement is safe')
    check(sql(f"select count(*) from public.audit_log where attachment_id='{item['id']}' and action='attachment_removed';") == '1', 'Exactly one deletion audit')
    # Completion freezes new and in-flight uploads and student removals.
    pending = reserve()
    sql(f"update public.clearance_requests set status='completed',current_step_order=null,completed_at=now(),completed_by='{uid('registrar')}' where id='{request}';")
    check(student('remove', p_attachment_id=current['id']) == {} and reserve() == {}, 'Completion freezes student changes')
    check(not finish(pending), 'Completion racing upload prevents publication')
    check(not student('list')['can_modify'], 'Completed request lists read-only files')
    sql(f"update public.clearance_requests set completed_at=now()-interval '179 days' where id='{request}';")
    check(all(row['id'] != current['id'] for row in rpc('attachment_cleanup_batch', {}, role='service_role')), 'Retention preserves files before 180 days')
    sql(f"update public.clearance_requests set completed_at=now()-interval '181 days' where id='{request}';")
    batch = rpc('attachment_cleanup_batch', {}, role='service_role')
    check(any(row['id'] == current['id'] for row in batch), 'Retention selects files 180 days after completion')
    for row in batch:
        sql(f"delete from storage.objects where name='{row['file_path']}';")
        rpc('attachment_deleted', dict(p_id=row['id']), role='service_role')
    check(sql(f"select actor_role from public.audit_log where attachment_id='{current['id']}' and action='attachment_expired';") == 'system', 'Retention audit correctly identifies system actor')
    sql(f"update public.request_attachments set created_at=now()-interval '2 hours' where state='pending';")
    check(len(rpc('attachment_cleanup_batch', {}, role='service_role')) == 8, 'Abandoned reservations are retryable cleanup work')
    # Failure counters commit and are shared with reference-only Check Status.
    for _ in range(5): student('list', p_reference='EVSU-QXNWG8FV', p_ip_hash='c'*64, p_device_hash='d'*64)
    check(student('list', p_ip_hash='c'*64, p_device_hash='d'*64) == {}, 'Five failed lookups block subsequent attachment access')
    check(rpc('student_lookup_reference', dict(p_reference=reference, p_ip_hash='c'*64,p_device_hash='d'*64), role='service_role')['requests'] == [], 'Status lookup shares attachment failure throttle')
    for _ in range(60): check(rpc('attachment_rate_limit', dict(p_ip_hash='e'*64), role='service_role'), 'IP request within budget')
    check(not rpc('attachment_rate_limit', dict(p_ip_hash='e'*64), role='service_role'), '61st IP request throttled')
    check(sql("select count(*) from cron.job where jobname='clearance-attachment-cleanup';") == '1', 'Retention cron registered')
    check(sql("select count(*) from pg_tables where schemaname in ('public','clearance_private') and not rowsecurity;") == '0', 'All application tables still have RLS')
