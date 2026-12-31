"""Private, bounded staff diagnostics on the disposable database only."""
def run(ctx):
    sql, check, root, uid = [ctx[k] for k in ('sql', 'check', 'root', 'uid')]
    sql((root/'supabase/migrations/202612270035_staff_photo_diagnostics.sql').read_text(encoding='utf-8'))
    # The preceding workflow suite deactivates its original signatories. This
    # test needs an active fixture before it exercises deactivation itself.
    sql(f"update public.profiles set is_active=true,must_change_password=false where id='{uid('saso')}';")
    call = "select public.record_staff_photo_failure('upload','storage','storage_policy_denied',403,'Unauthorized');"
    sql(call, role='authenticated', actor=uid('saso'))
    check(sql('select count(*) from public.staff_photo_diagnostics;', role='authenticated', actor=uid('admin')) == '1', 'Admin can read staff photo failures')
    for who in ('saso', 'registrar'):
        check(sql('select count(*) from public.staff_photo_diagnostics;', role='authenticated', actor=uid(who)) == '0', 'Other staff cannot read photo diagnostics')
    sql(call, role='anon', error='permission denied')
    sql('select * from public.staff_photo_diagnostics;', role='anon', error='permission denied')
    sql("insert into public.staff_photo_diagnostics(actor_id,stage,exception_type,reason) values(auth.uid(),'upload','storage','operation_failed');", role='authenticated', actor=uid('admin'), error='permission denied')
    sql("set request.jwt.claims='{\"amr\":[{\"method\":\"recovery\"}]}';" + call, role='authenticated', actor=uid('admin'), error='unavailable')
    sql(f"update public.profiles set is_active=false where id='{uid('saso')}';")
    sql(call, role='authenticated', actor=uid('saso'), error='unavailable')
    sql(f"update public.profiles set is_active=true where id='{uid('saso')}';")
    sql("select public.record_staff_photo_failure('upload','storage','raw_secret_url',403,null);", role='authenticated', actor=uid('saso'), error='check constraint')
    sql(call * 25, role='authenticated', actor=uid('saso'))
    check(sql('select count(*) from public.staff_photo_diagnostics;') == '20', 'Per-user diagnostic flood capped at 20 per minute')
    for _ in range(5):
        sql("update public.staff_photo_diagnostics set occurred_at=now()-interval '2 minutes';")
        sql(call * 25, role='authenticated', actor=uid('saso'))
    check(sql('select count(*) from public.staff_photo_diagnostics;') == '100', 'Daily diagnostic cap is enforced')
    check(sql("select relrowsecurity from pg_class where oid='public.staff_photo_diagnostics'::regclass;") == 't', 'Photo diagnostic RLS enabled')
