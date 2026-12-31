"""Atomic staff email changes, stale JWT denial and diagnostics on synthetic data."""
import json


def run(ctx):
    sql, check, root, uid = [ctx[k] for k in ('sql', 'check', 'root', 'uid')]
    # Complete only the local Auth stub. Hosted auth.users already has these fields.
    sql('''alter table auth.users add column email text, add column email_change text,
      add column raw_app_meta_data jsonb default '{}', add column recovery_token text,
      add column confirmation_token text, add column email_change_token_new text,
      add column email_change_token_current text;
      update auth.users u set email=p.email from public.profiles p where p.id=u.id;''')
    sql((root/'supabase/migrations/202612300036_staff_account_recovery.sql').read_text(encoding='utf-8'))
    admin, staff, registrar = uid('admin'), uid('saso'), uid('registrar')
    sql("update public.app_settings set value='[\"example.invalid\"]' where key='allowed_staff_email_domains';")
    sql(f"update public.profiles set is_active=true,must_change_password=false where id in ('{admin}','{staff}','{registrar}');")
    old = sql(f"select email from auth.users where id='{staff}';")
    prepare = lambda email, actor=admin: f"select public.prepare_staff_email_change('{actor}','{staff}','{email}');"
    sql(prepare('new@example.invalid'), role='authenticated', actor=admin, error='permission denied')
    sql(prepare('new@example.invalid', registrar), role='service_role', error='Admin required')
    sql(prepare('new@example.invalid', staff), role='service_role', error='Admin required')
    sql(prepare('a@sub.example.invalid'), role='service_role', error='not allowed')
    sql(prepare('a@other.invalid'), role='service_role', error='not allowed')
    sql(prepare(old), role='service_role', error='unchanged')
    occupied = sql(f"select email from auth.users where id='{registrar}';")
    sql(prepare(occupied), role='service_role', error='registered')
    sql(f"update auth.users set email='self@example.invalid' where id='{staff}';", error='Authorized email change required')
    sql(f"update auth.users set email_change='self@example.invalid' where id='{staff}';", error='Ask your Admin')
    sql(f"update public.profiles set email='self@example.invalid' where id='{staff}';", role='authenticated',actor=staff,error='permission denied')
    current_session = uid('before-email-change-session')
    sql(f"insert into auth.sessions(id,user_id) values('{current_session}','{staff}');")
    change = json.loads(sql(prepare('  New@Example.Invalid  '), role='service_role'))
    check(change['email']=='new@example.invalid', 'Email normalized on the server')
    check(sql(f"select raw_app_meta_data->>'staff_email_change_id' from auth.users where id='{staff}';")==change['id'], 'Authorization saved before GoTrue updates the email')
    # Match GoTrue: SetEmail runs before its separate app_metadata update.
    apply = f"update auth.users set email='new@example.invalid' where id='{staff}';"
    # Simulate an outbox failure: neither Auth nor profile may partially commit.
    sql("alter table public.notification_log add constraint test_notice_failure check(notification_type<>'staff_email_changed');")
    sql(apply,error='test_notice_failure')
    check(sql(f"select email from auth.users where id='{staff}';")==old, 'Auth rollback on notification failure')
    check(sql(f"select email from public.profiles where id='{staff}';")==old, 'Profile rollback on notification failure')
    sql('alter table public.notification_log drop constraint test_notice_failure;')
    sql(apply)
    check(sql(f"select email from public.profiles where id='{staff}';")=='new@example.invalid', 'Profile and Auth email commit together')
    check(sql(f"select count(*) from auth.sessions where user_id='{staff}';")=='0', 'Existing Auth refresh sessions removed')
    check(sql(f"select recipient from public.notification_log where profile_id='{staff}' and notification_type='staff_email_changed';")==old, 'Exactly one notice goes to the old address')
    check(sql(f"select count(*) from public.setup_audit_log where actor_id='{admin}' and operation='CHANGE_EMAIL';")=='1', 'Audit keeps the acting Admin')
    claims = lambda session: "set request.jwt.claims='"+json.dumps({'session_id':session,'amr':[{'method':'password'}]})+"';"
    sql(claims(current_session)+"select clearance_private.actor_role();", role='authenticated',actor=staff,error='sign in again')
    check(sql(f"select public.staff_session_is_current('{staff}','{current_session}');",role='service_role')=='f', 'Edge Function session check rejects stale JWT')
    # RLS may short-circuit or raise from actor_role; both block a stale session.
    check(sql(claims(current_session)+"select clearance_private.staff_session_current();",role='authenticated',actor=staff)=='f','RLS guard rejects the old session')
    fresh = uid('after-email-change-session')
    sql(f"insert into auth.sessions(id,user_id) values('{fresh}','{staff}');")
    check(sql(claims(fresh)+"select clearance_private.actor_role();",role='authenticated',actor=staff)=='staff','Fresh sign-in restores staff access')
    sql("insert into public.staff_account_diagnostics(operation,stage,error_code,exception_type) values('recovery','send_email','over_email_send_rate_limit','AuthApiError');",role='service_role')
    check(sql('select count(*) from public.staff_account_diagnostics;',role='authenticated',actor=admin)=='1','Admin reads actual diagnostic code')
    check(sql('select count(*) from public.staff_account_diagnostics;',role='authenticated',actor=registrar)=='0','Registrar cannot read diagnostics')
    check(sql(claims(fresh)+'select count(*) from public.staff_account_diagnostics;',role='authenticated',actor=staff)=='0','Staff cannot read diagnostics')
    sql('select * from public.staff_account_diagnostics;',role='anon',error='permission denied')
    sql("insert into public.staff_account_diagnostics(operation,stage,error_code,exception_type) values('x','x','x','x');",role='authenticated',actor=admin,error='permission denied')
    key='a'*64
    for _ in range(5):
        check(sql(f"select public.staff_recovery_rate_limit('code','{key}');",role='service_role')=='t','Recovery code attempt budget available')
    check(sql(f"select public.staff_recovery_rate_limit('code','{key}');",role='service_role')=='f','Sixth code attempt is blocked')
    check(sql("select count(*) from pg_tables where schemaname in ('public','clearance_private') and not rowsecurity;")=='0','Every application table still has RLS')
