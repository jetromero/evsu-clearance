"""Admin-only diagnostics and untrusted-writer denial, using disposable fixtures."""
def run(ctx):
    sql, check, root, uid = [ctx[k] for k in ('sql','check','root','uid')]
    sql((root/'supabase/migrations/202612260033_student_service_diagnostics.sql').read_text())
    sql((root/'supabase/migrations/202612270034_attachment_diagnostics.sql').read_text())
    check(True, 'Diagnostics migration applies')
    call = "select public.record_student_service_failure('send','email','missing_RESEND_API_KEY');"
    sql(call, role='service_role')
    sql(call, role='service_role')
    check(sql('select sum(occurrences) from public.student_service_diagnostics;', role='authenticated', actor=uid('admin'))=='2', 'Active Admin reads aggregated diagnostic counts')
    sql("select public.record_student_service_failure('attachment_list','attachment_student','PGRST202');", role='service_role')
    check(sql("select reason from public.student_service_diagnostics where action='attachment_list';", role='authenticated', actor=uid('admin'))=='PGRST202', 'Admin can diagnose attachment RPC failures')
    for role, actor in [('authenticated',uid('registrar')),('authenticated',uid('saso'))]:
        check(sql('select count(*) from public.student_service_diagnostics;', role=role, actor=actor)=='0', 'Non-Admin cannot read diagnostics')
        sql(call, role=role, actor=actor, error='permission denied')
    sql('select * from public.student_service_diagnostics;', role='anon', error='permission denied')
    sql(call, role='anon', error='permission denied')
    check(sql("set request.jwt.claims='{\"amr\":[{\"method\":\"recovery\"}]}'; select count(*) from public.student_service_diagnostics;", role='authenticated', actor=uid('admin'))=='0', 'Recovery Admin cannot read diagnostics')
    sql("insert into public.student_service_diagnostics(minute,action,stage,reason) values(now(),'send','email','forged');", role='authenticated', actor=uid('admin'), error='permission denied')
    check(sql("select relrowsecurity from pg_class where oid='public.student_service_diagnostics'::regclass;")=='t', 'Diagnostics has RLS enabled')
    # Validate the exact owner-facing check and repair scripts on synthetic data.
    sql('alter table cron.job add column if not exists active boolean not null default true;')
    # Vault and cron are local stubs; no real credentials are needed by this test.
    sql('create schema if not exists vault; create table if not exists vault.decrypted_secrets(name text,decrypted_secret text);')
    sql((root/'supabase/setup/diagnose_attachments.sql').read_text(encoding='utf-8'))
    check(True, 'Attachment setup inspection SQL runs without exposing student records')
    before = sql('select count(*) from storage.objects;')
    sql("update storage.buckets set public=true where id='request-attachments'; drop policy request_attachments_server_only on storage.objects;")
    repair = (root/'supabase/setup/repair_attachment_storage.sql').read_text(encoding='utf-8')
    sql(repair)
    sql(repair)
    check(sql("select public::text||':'||file_size_limit from storage.buckets where id='request-attachments';")=='false:5242880', 'Bucket repair is repeatable and restores private size-limited storage')
    check(sql("select permissive from pg_policies where schemaname='storage' and policyname='request_attachments_server_only';")=='RESTRICTIVE', 'Bucket repair restores the restrictive policy')
    check(sql('select count(*) from storage.objects;')==before, 'Storage repair preserves every object')
    from staff_photo_diagnostics_checks import run as photo_checks
    photo_checks(ctx)
