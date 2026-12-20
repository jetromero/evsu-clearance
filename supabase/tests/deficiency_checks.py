"""Deficiency checks using the isolated database harness, never a hosted project."""
import json
from concurrent.futures import ThreadPoolExecutor


def run(ctx):
    sql, rpc, check = (ctx[key] for key in ('sql', 'rpc', 'check'))
    uid, quote, submit, history = (ctx[key] for key in ('uid', 'quote', 'submit', 'history'))
    root, positions = ctx['root'], ctx['positions']
    sql((root / 'supabase/migrations/202611250018_request_deficiencies.sql').read_text(encoding='utf-8'))
    check(sql("select count(*) from pg_tables where schemaname in ('public','clearance_private') and not rowsecurity;") == '0',
          'Deficiency migration executes and all application tables retain RLS')
    # Restore the original directory after earlier tests of position reassignment.
    for name, role, position, department, active, password_required in ctx['users']:
        sql(f"update public.profiles set position_id={quote(position)}, department_id={quote(department)}, "
            f"is_active={quote(active)},must_change_password={quote(password_required)} where id='{uid(name)}';")
    request = rpc('submit_clearance_request', submit('DEF-001'))['request_id']

    def add(actor='accountant', status='submitted', error=None, **fields):
        params = dict(p_request_id=request, p_type='inc', p_remarks='PRIVATE-DEF-REMARK',
                      p_expected_status=status, p_subject_code='PRIVATE-DEF-SUBJECT',
                      p_subject_title='PRIVATE-DEF-TITLE', p_term_received='1st Semester, A.Y. 2024-2025')
        params.update(fields)
        return rpc('add_request_deficiency', params, role='authenticated', actor=uid(actor), error=error)

    def resolve(item, actor='accountant', status='submitted', error=None, remarks='PRIVATE-DEF-RESOLUTION'):
        return rpc('resolve_request_deficiency', dict(p_deficiency_id=item, p_remarks=remarks,
                   p_expected_status=status), role='authenticated', actor=uid(actor), error=error)

    def listed(actor='accountant', error=None):
        return rpc('list_request_deficiencies', dict(p_request_id=request),
                   role='authenticated', actor=uid(actor), error=error)

    def counts():
        return sql(f"select (select count(*) from public.request_deficiencies where request_id='{request}'), "
                   f"(select count(*) from public.audit_log where request_id='{request}');")

    def notifications():
        return sql(f"select (select count(*) from public.notification_log where request_id='{request}'), "
                   f"(select count(*) from public.in_app_notifications where request_id='{request}');")

    for table in ('request_deficiencies', 'deficiency_types', 'deficiency_type_positions'):
        sql(f'select * from public.{table};', role='anon', error='permission denied')
    for name, params in (
        ('list_request_deficiencies', dict(p_request_id=request)),
        ('add_request_deficiency', dict(p_request_id=request, p_type='inc', p_remarks='x', p_expected_status='submitted')),
        ('resolve_request_deficiency', dict(p_deficiency_id=uid('missing'), p_remarks='x', p_expected_status='submitted')),
    ):
        rpc(name, params, error='permission denied')
    for actor in ('admin', 'registrar', 'accountant'):
        for statement in ('insert into public.request_deficiencies default values;',
                          'update public.request_deficiencies set resolved_at=now();',
                          'delete from public.request_deficiencies;'):
            sql(statement, role='authenticated', actor=uid(actor), error='permission denied')
    sql(f"select clearance_private.lock_deficiency_request('{request}','submitted','x');",
        role='authenticated', actor=uid('admin'), error='permission denied')

    before = counts()
    for actor in ('saso', 'wrong-head'):
        add(actor, error='Request unavailable')
        listed(actor, error='Request unavailable')
    for actor in ('disabled', 'password-required', 'unprovisioned'):
        add(actor, error='active staff')
        listed(actor, error='Request unavailable')
    for remarks in (None, '', '  ', '\t\n ', 'x' * 2001):
        add(p_remarks=remarks, error='Remarks are required')
    add(status=None, error='status changed')
    add(status='completed', error='status changed')
    for field in ('p_subject_code', 'p_subject_title', 'p_term_received'):
        add(**{field: None}, error='Subject code')
    add(p_subject_code='\t\n', error='Subject code')
    add(p_type='other', error='description is required')
    add(p_type='missing', error='active deficiency type')
    for method in ('recovery', 'invite'):
        claims = "SET request.jwt.claims=" + quote(json.dumps({'amr': [{'method': method}]})) + ';'
        sql(claims + f"select public.add_request_deficiency('{request}','inc','remarks','submitted');",
            role='authenticated', actor=uid('admin'), error='active staff')
        sql(claims + f"select public.list_request_deficiencies('{request}');",
            role='authenticated', actor=uid('admin'), error='Request unavailable')
        check(sql(claims + 'select count(*) from public.request_deficiencies;', role='authenticated', actor=uid('admin')) == '0',
              f'{method} session sees no deficiency rows')
    check(counts() == before, 'Invalid additions produce neither deficiencies nor audit entries')

    notice_before = notifications()
    first = add()['deficiency_id']
    second = add('department_head')['deficiency_id']
    third = add('registrar')['deficiency_id']
    fourth = add('admin', p_type='other', p_description='PRIVATE-DEF-DESCRIPTION')['deficiency_id']
    check(notifications() == notice_before, 'Deficiency additions create no email, push or inbox events')
    check(sql(f"select count(*) from public.audit_log where request_id='{request}' and deficiency_id is not null;") == '4',
          'Every addition has exactly one audit entry linked to its deficiency')
    for actor in ('accountant', 'alumni_coordinator', 'department_head', 'registrar', 'admin'):
        check(len(listed(actor)['deficiencies']) == 4, f'{actor} can list saved-flow deficiencies before their turn')
    for actor in ('saso', 'wrong-head', 'disabled', 'password-required', 'unprovisioned'):
        check(sql(f"select count(*) from public.request_deficiencies where request_id='{request}';",
                  role='authenticated', actor=uid(actor)) == '0', f'{actor}: direct SELECT RLS hides deficiencies')
        resolve(first, actor, error='active staff' if actor in ('disabled', 'password-required', 'unprovisioned') else 'Request unavailable')
    sql(f"update public.profiles set is_active=false where id='{uid('accountant')}';")
    listed(error='Request unavailable')
    sql(f"update public.profiles set is_active=true,position_id='{positions['saso']}' where id='{uid('accountant')}';")
    listed(error='Request unavailable')
    sql(f"update public.profiles set position_id='{positions['accountant']}' where id='{uid('accountant')}';")

    check(history('DEF-001', '2000-01-03')['requests'] == [], 'Wrong birthdate returns no deficiency information')
    student = history(' def-001 ')['requests'][0]
    check(len(student['open_deficiencies']) == 4, 'Correct normalized credentials return open deficiencies')
    check(student['open_deficiencies'][0]['deadline'] is None and
          student['open_deficiencies'][0]['term_received'] == '1st Semester, A.Y. 2024-2025',
          'Term is free text and completion deadline is optional')
    check(all(not ({'created_by', 'resolved_by', 'actor_id'} & row.keys()) for row in student['open_deficiencies']),
          'Student deficiency response contains no staff identifiers')
    check(all(not row['action'].startswith('deficiency_') for row in student['history']),
          'Student timeline excludes deficiency audit entries')
    for remarks in (None, '', '\n\t', 'x' * 2001):
        resolve(first, remarks=remarks, error='Remarks are required')
    resolve(first, status='in_progress', error='status changed')
    resolve(uid('missing'), error='Request unavailable')
    resolve(first)
    resolve(first, error='already resolved')
    check(sql(f"select resolved_at is not null and resolved_by='{uid('accountant')}' and remarks='PRIVATE-DEF-REMARK' "
              f"from public.request_deficiencies where id='{first}';") == 't',
          'Resolution records time and actor without overwriting original remarks')
    student = history('DEF-001')['requests'][0]
    check(len(student['open_deficiencies']) == 3 and 'PRIVATE-DEF-RESOLUTION' not in json.dumps(student),
          'Resolved entries and their private resolution remarks disappear from student response')
    check(notifications() == notice_before, 'Resolution also creates no notification events')

    # Concurrent double-taps must produce one resolution and exactly one audit.
    def race(_):
        try:
            resolve(second)
            return 'ok'
        except AssertionError as exc:
            if 'already resolved' in str(exc):
                return 'already resolved'
            raise
    with ThreadPoolExecutor(max_workers=2) as executor:
        outcomes = list(executor.map(race, range(2)))
    check(sorted(outcomes) == ['already resolved', 'ok'], 'Concurrent resolution succeeds exactly once')
    check(sql(f"select count(*) from public.audit_log where deficiency_id='{second}' and action='deficiency_resolved';") == '1',
          'Concurrent resolution writes exactly one audit entry')

    # Admin-only configuration, including allowed positions per type.
    sql("insert into public.deficiency_types(code,name) values ('custom','Custom');", role='authenticated', actor=uid('registrar'), error='row-level security')
    sql("insert into public.deficiency_types(code,name) values ('custom','Custom');", role='authenticated', actor=uid('admin'))
    sql("update public.deficiency_types set name='Renamed' where code='custom';", role='authenticated', actor=uid('admin'))
    sql("update public.deficiency_types set requires_academic_details=false where code='inc';", role='authenticated', actor=uid('admin'), error='check constraint')
    permission = f"type='inc' and position_id='{positions['accountant']}'"
    sql(f'delete from public.deficiency_type_positions where {permission};', role='authenticated', actor=uid('registrar'))
    check(sql(f'select count(*) from public.deficiency_type_positions where {permission};') == '1',
          'Registrar cannot remove position permissions')
    sql(f'delete from public.deficiency_type_positions where {permission};', role='authenticated', actor=uid('admin'))
    add(error='not permitted')
    resolve(third, error='not permitted')
    resolve(third, actor='registrar')
    sql(f"insert into public.deficiency_type_positions values ('inc','{positions['accountant']}');", role='authenticated', actor=uid('admin'))
    sql("update public.deficiency_types set is_active=false where code='inc';", role='authenticated', actor=uid('admin'))
    add(error='active deficiency type')
    # A deactivated type remains resolvable and retains its history.
    sql("update public.deficiency_types set is_active=true where code='inc';", role='authenticated', actor=uid('admin'))
    retired = add()['deficiency_id']
    sql("update public.deficiency_types set is_active=false where code='inc';", role='authenticated', actor=uid('admin'))
    resolve(retired)
    sql("delete from public.deficiency_types where code='inc';", role='authenticated', actor=uid('admin'), error='foreign key')
    sql("update public.deficiency_types set is_active=true where code='inc';", role='authenticated', actor=uid('admin'))

    # Deficiencies survive rejection/resubmission; no automatic rejection/approval.
    ctx['review_verification'](request)
    add(status='submitted', error='status changed')
    active = add(status='in_progress')['deficiency_id']
    ctx['sign'](request, 1, 'reject', remarks='Open the app for next steps')
    add(status='rejected')
    resolve(active, status='in_progress', error='status changed')
    resolve(active, status='rejected')
    ctx['resubmit'](request, 'DEF-001')
    check(any(item['id'] == fourth for item in listed()['deficiencies']), 'Deficiencies persist after resubmission')
    for step, actor in ((1, 'accountant'), (2, 'alumni_coordinator'), (3, 'department_head')):
        ctx['sign'](request, step, 'approve', actor=actor)
    final = add('registrar', status='awaiting_final_confirmation')['deficiency_id']
    resolve(final, actor='admin', status='awaiting_final_confirmation')
    ctx['complete'](request)
    for actor in ('admin', 'registrar', 'accountant'):
        add(actor, status='completed', error='read-only')
        resolve(fourth, actor=actor, status='completed', error='read-only')
        check(len(listed(actor)['deficiencies']) > 0, f'{actor} can read historical deficiencies after completion')
    check(history('DEF-001')['requests'][0]['status'] == 'completed', 'Completed student lookup still works')
    check('PRIVATE-DEF-' not in sql(f"select row_to_json(n) from public.notification_log n where request_id='{request}';"),
          'Lifecycle email snapshots, queue titles and push bodies exclude deficiency details')
    check('PRIVATE-DEF-' not in sql(f"select row_to_json(n) from public.in_app_notifications n where request_id='{request}';"),
          'Lifecycle inbox text excludes deficiency details')
    # The existing CSV builders use explicit allowlists and do not consume audit rows.
    for path in ('lib/requests/data/request_list_repository.dart', 'lib/analytics/data/analytics_csv.dart'):
        check('deficien' not in (root / path).read_text(encoding='utf-8').lower(),
              f'CSV source remains separate from deficiencies: {path}')

    # A separate student avoids other tests spending this lookup's throttle budget.
    throttle_request = rpc('submit_clearance_request', submit('DEF-THROTTLE'))['request_id']
    add(p_request_id=throttle_request)
    for _ in range(19):
        check(history('DEF-THROTTLE', '2000-01-03')['requests'] == [], 'Failed credentials consume lookup budget')
    check(len(history('DEF-THROTTLE')['requests'][0]['open_deficiencies']) == 1, '20th lookup returns deficiencies')
    limited = history('DEF-THROTTLE')
    check(limited.get('temporarily_unavailable') is True and limited['requests'] == [],
          '21st lookup is throttled and returns no deficiency details')
    check(sql("select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace "
              "where n.nspname='public' and p.proname in ('add_request_deficiency','resolve_request_deficiency','list_request_deficiencies') "
              "and has_function_privilege('anon',p.oid,'execute');") == '0',
          'No anonymous execute grant on any deficiency staff RPC')
