"""Committed request budgets cannot be bypassed by invalid JSON or concurrency."""
from concurrent.futures import ThreadPoolExecutor


def run(ctx):
    sql, check, root = ctx['sql'], ctx['check'], ctx['root']
    sql((root / 'supabase/migrations/202612260029_public_endpoint_limits.sql').read_text(encoding='utf-8'))
    ip = 'e' * 64
    call = f"select public.student_endpoint_rate_limit('recover','{ip}');"
    for role in ('anon', 'authenticated'):
        sql(call, role=role, error='permission denied')
    sql('select * from clearance_private.student_access_events;', role='authenticated', error='permission denied')
    check(sql("select public.student_endpoint_rate_limit('unknown','"+ip+"');", role='service_role') == 'f', 'Unknown budget action fails closed')
    check(sql("select public.student_endpoint_rate_limit('send','bad');", role='service_role') == 'f', 'Invalid IP hashes fail closed')
    with ThreadPoolExecutor(max_workers=12) as pool:
        results = list(pool.map(lambda _: sql(call, role='service_role'), range(16)))
    check(results.count('t') == 10, 'Parallel recovery attempts cannot exceed 10 per IP in 15 minutes')
    check(sql(f"select count(*) from clearance_private.student_access_events where kind='edge:recover' and ip_hash='{ip}';") == '10', 'Blocked requests do not grow the event table')
    check(sql(f"select public.student_endpoint_rate_limit('send','{ip}');", role='service_role') == 't', 'Independent action budgets preserve OTP sends')
    check(sql("select public.student_endpoint_rate_limit('recover','"+'f'*64+"');", role='service_role') == 't', 'Different IP has its own budget')
    sql(f"update clearance_private.student_access_events set created_at=clock_timestamp()-interval '16 minutes' where kind='edge:recover' and ip_hash='{ip}';")
    check(sql(call, role='service_role') == 't', 'Requests work again after the rate window')
    for action, quota in [('send',30),('verify',60),('submit',20),('lookup',60)]:
        sql(f"delete from clearance_private.student_access_events where kind='edge:{action}' and ip_hash='{ip}';")
        sql(f"insert into clearance_private.student_access_events(kind,ip_hash) select 'edge:{action}','{ip}' from generate_series(1,{quota});")
        check(sql(f"select public.student_endpoint_rate_limit('{action}','{ip}');", role='service_role') == 'f', f'{action} budget stops at {quota} attempts')
