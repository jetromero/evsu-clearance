"""Run against an ISOLATED local PostgreSQL cluster, never a hosted project.

Uses only Python's standard library and psql. Creates a uniquely named throwaway
database, emulates Supabase's Auth roles/default grants, applies the migrations,
tests permissions and workflows, and drops only that throwaway database.
The Auth stub checks database behavior; it does not emulate GoTrue or HTTP.
Usage: python supabase/tests/run_schema_checks.py --port 55439
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import re
from pathlib import Path
import shutil
import subprocess
import uuid

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--port', type=int, required=True)
parser.add_argument('--diagnostics-only', action='store_true')
parser.add_argument('--staff-accounts-only', action='store_true')
parser.add_argument('--release-only', action='store_true')
parser.add_argument('--audit-only', action='store_true',
                    help='Repeat final audit checks from the synthetic snapshot made by a full run.')
args = parser.parse_args()
psql = shutil.which('psql')
if not psql:
    raise SystemExit('Install PostgreSQL and add its bin directory to PATH.')
root = Path(__file__).resolve().parents[2]
database = 'evsu_schema_test_' + uuid.uuid4().hex[:12]
checks = 0
audit_snapshot = root / '.dart_tool/system-audit-fixture.sql'


def sql(source, *, db=None, role=None, actor=None, error=None):
    prefix = ''
    if role:
        assert role in ('anon', 'authenticated', 'service_role')
        prefix = f'SET ROLE {role};\n'
    if actor:
        prefix += f"SET request.jwt.claim.sub = '{actor}';\n"
    process = subprocess.run(
        [psql, '-X', '-qAt', '-v', 'ON_ERROR_STOP=1', '-h', '127.0.0.1',
         '-p', str(args.port), '-U', 'postgres', '-d', db or database],
        input=prefix + source, text=True, capture_output=True, encoding='utf-8',
    )
    if error is not None:
        check(process.returncode != 0 and error.lower() in process.stderr.lower(),
              f'Expected rejection: {error}', process.stderr)
        return None
    if process.returncode:
        raise AssertionError(process.stderr + '\nSQL: ' + source[:600])
    return process.stdout.strip()


def check(condition, label, details=''):
    global checks
    if not condition:
        raise AssertionError(label + '\n' + details)
    checks += 1
    print(f'PASS {checks}: {label}')


def uid(label):
    return str(uuid.uuid5(uuid.NAMESPACE_URL, 'evsu-test/' + label))


def quote(value):
    if value is None:
        return 'null'
    if isinstance(value, bool):
        return 'true' if value else 'false'
    return "'" + str(value).replace("'", "''") + "'"


def rpc(name, params, *, role='anon', actor=None, error=None):
    call = ', '.join(f'{key} => {quote(value)}' for key, value in params.items())
    result = sql(f'select to_json(public.{name}({call}));', role=role, actor=actor, error=error)
    return json.loads(result) if result else None


def submit(student, kind='alumni', **overrides):
    params = dict(
        p_student_id=student, p_student_name='Test Student', p_birthdate='2000-01-02',
        p_email='student@example.invalid', p_program_id=uid('program-a'),
        p_academic_term_id=uid('term'), p_student_type_code=kind,
        p_privacy_consent=True, p_privacy_notice_version='test-v1',
        p_device_push_token='private-test-push-token',
    )
    params.update(overrides)
    return params


def act(request_id, action, actor, remarks=None, error=None):
    return rpc('act_on_clearance_request', dict(p_request_id=request_id,
               p_action=action, p_remarks=remarks), role='authenticated',
               actor=uid(actor), error=error)


def visible(request_id, actor):
    return sql(f"select count(*) from public.clearance_requests where id='{request_id}';",
               role='authenticated', actor=uid(actor)) == '1'


def history(student, birthdate='2000-01-02'):
    return rpc('get_student_clearance_history', dict(p_student_id=student, p_birthdate=birthdate))


def resubmit(request_id, student, **overrides):
    params = dict(p_request_id=request_id, p_student_id=student, p_birthdate='2000-01-02',
                  p_student_name='Test Student Corrected', p_email='corrected@example.invalid',
                  p_privacy_consent=True, p_privacy_notice_version='test-v1')
    params.update(overrides)
    return rpc('resubmit_clearance_request', params)


sql(f'create database {database};', db='postgres')
try:
    if args.audit_only or args.diagnostics_only or args.staff_accounts_only or args.release_only:
        sql("""do $$ begin
          if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
          if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
          if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
        end $$;""")
        if not audit_snapshot.is_file():
            raise SystemExit('Run the complete schema suite first to create its synthetic audit fixture.')
        sql(audit_snapshot.read_text(encoding='utf-8'))
        if args.staff_accounts_only or args.release_only:
            for number in ('030', '031', '032', '033', '034', '035'):
                file = next((root/'supabase/migrations').glob('*'+number+'_*.sql'))
                sql(file.read_text(encoding='utf-8'))
            from staff_account_checks import run
            run(globals())
            if args.release_only:
                from release_pin_checks import run as release_checks
                release_checks(globals())
            print(f'All {checks} staff account checks passed.')
            raise SystemExit(0)
        if args.diagnostics_only:
            for number in ('030', '031', '032'):
                file = next((root/'supabase/migrations').glob('202612260'+number+'*.sql'))
                sql(file.read_text(encoding='utf-8'))
            from student_diagnostics_checks import run
            run(globals())
            print(f'All {checks} diagnostics checks passed.')
            raise SystemExit(0)
        from system_audit_checks import run as run_system_audit_checks
        run_system_audit_checks(globals())
        print(f'\nAll {checks} final audit checks passed.')
        raise SystemExit(0)
    # Supabase's roles are cluster-wide; create them only if absent.
    sql("""
    do $$ begin
      if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
      if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
      if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
    end $$;
    create schema auth;
    create table auth.users(id uuid primary key);
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
    $$;
    create function auth.jwt() returns jsonb language sql stable as $$
      select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb;
    $$;
    grant usage on schema auth to anon, authenticated, service_role;
    grant execute on function auth.uid() to anon, authenticated, service_role;
    grant usage on schema public to anon, authenticated, service_role;
    alter default privileges grant all on tables to anon, authenticated, service_role;
    alter default privileges grant execute on functions to anon, authenticated, service_role;
    """)
    sql((root / 'supabase/migrations/202610280001_clearance_schema.sql').read_text(encoding='utf-8'))
    check(True, 'Migration executes successfully on fresh PostgreSQL')
    check(sql("select count(*) from pg_tables where schemaname in ('public','clearance_private') and not rowsecurity;") == '0',
          'Every application table has RLS enabled')
    check(sql('select count(*) from public.clearance_steps;') == '17', 'All 17 steps across three flows seeded')
    check(sql("select string_agg(p.code, ',' order by s.step_order) from public.clearance_steps s join public.positions p on p.id=s.position_id where s.student_type_code='alumni';") == 'accountant,alumni_coordinator,department_head', 'Alumni remains exactly the approved three-step flow')

    sql(f"""
      insert into public.departments(id,code,name) values
        ('{uid('dept-a')}','TEST-A','Test Department A'), ('{uid('dept-b')}','TEST-B','Test Department B');
      insert into public.programs(id,department_id,code,name) values
        ('{uid('program-a')}','{uid('dept-a')}','TEST-A1','Test Program A'),
        ('{uid('program-b')}','{uid('dept-b')}','TEST-B1','Test Program B');
      insert into public.academic_terms(id,code,name,starts_on,ends_on,accepts_requests) values
        ('{uid('term')}','TEST-TERM','Test Term','2026-01-01','2026-12-31',true),
        ('{uid('closed-term')}','TEST-CLOSED','Closed Term','2025-01-01','2025-12-31',false);
    """)
    positions = json.loads(sql('select json_object_agg(code,id) from public.positions;'))
    reasons = json.loads(sql('select json_object_agg(code,id) from public.reasons;'))
    users = [('admin', 'admin', None, None, True, False),
             ('registrar', 'registrar', None, None, True, False),
             ('wrong-head', 'staff', positions['department_head'], uid('dept-b'), True, False),
             ('disabled', 'staff', positions['saso'], None, False, False),
             ('password-required', 'staff', positions['saso'], None, True, True)]
    users += [(code, 'staff', pos, uid('dept-a'), True, False) for code, pos in positions.items()]
    for name, role, position, department, active, password_required in users:
        sql(f"insert into auth.users values ('{uid(name)}');")
        sql('insert into public.profiles(id,full_name,email,role,position_id,department_id,is_active,must_change_password) values (' + ','.join(quote(v) for v in [uid(name), name, name+'@example.invalid', role, position, department, active, password_required]) + ');')
    sql(f"insert into auth.users values ('{uid('unprovisioned')}');")
    for table in ['profiles','clearance_requests','clearance_approvals','exit_survey_responses','audit_log','notification_log']:
        sql(f'select * from public.{table};', role='anon', error='permission denied')
    check(sql('select count(*) from public.reasons;', role='anon') == '4', 'Anonymous users can read safe dropdown options')
    sql("insert into public.clearance_requests default values;", role='anon', error='permission denied')
    sql("select clearance_private.actor_role();", role='anon', error='permission denied')
    sql(f"update public.profiles set role='admin' where id='{uid('saso')}';", role='authenticated', actor=uid('saso'), error='permission denied')
    sql(f"update public.profiles set must_change_password=false where id='{uid('password-required')}';", role='authenticated', actor=uid('password-required'), error='permission denied')
    sql('insert into public.profiles default values;', role='authenticated', actor=uid('admin'), error='permission denied')
    rpc('act_on_clearance_request', dict(p_request_id=uid('missing'), p_action='approve'), error='permission denied')
    sql(f"select clearance_private.save_exit_survey('{uid('missing')}',null,null,null);", role='authenticated', actor=uid('admin'), error='permission denied')

    rpc('submit_clearance_request', submit('BAD-CONSENT', p_privacy_consent=False), error='consent')
    rpc('submit_clearance_request', submit('BAD-BIRTHDATE', p_birthdate='2099-01-01'), error='birthdate')
    rpc('submit_clearance_request', submit('CLOSED-TERM', p_academic_term_id=uid('closed-term')), error='not accepting')
    check(rpc('submit_clearance_request', submit('EXEMPT', 'regular_fhe'))['status'] == 'not_required', 'FHE exemption creates no request')
    check(sql("select count(*) from public.clearance_requests;") == '0', 'Rejected submissions and exemptions leave no partial rows')
    rpc('submit_clearance_request', submit('NO-SURVEY', 'undergraduate', p_undergraduate_category='transferee'), error='reason')
    rpc('submit_clearance_request', submit('BAD-OTHER', 'undergraduate', p_undergraduate_category='transferee', p_reason_id=reasons['other']), error='Other')
    rpc('submit_clearance_request', submit('NO-DESTINATION', 'undergraduate', p_undergraduate_category='shiftee', p_reason_id=reasons['financial']), error='destination')
    shifted = rpc('submit_clearance_request', submit('SHIFT-001', 'undergraduate', p_undergraduate_category='shiftee', p_reason_id=reasons['other'], p_other_reason='Test reason', p_destination_program_id=uid('program-b')))
    check(sql(f"select count(*) from public.exit_survey_responses where request_id='{shifted['request_id']}';") == '1', 'Shiftee survey and destination saved atomically')
    rpc('submit_clearance_request', submit('SHIFT-001', 'alumni'), error='could not be accepted')

    result = rpc('submit_clearance_request', submit('GRAD-001', 'graduating'))
    request = result['request_id']
    check(not visible(request, 'saso'), 'Staff cannot see unverified requests')
    check(visible(request, 'registrar') and visible(request, 'admin'), 'Registrar and Admin can read requests')
    check(not visible(request, 'unprovisioned'), 'Auth users without profiles have no request access')
    check(history('GRAD-001', '2000-01-03')['requests'] == [], 'Wrong birthdate reveals no history')
    check(history('UNKNOWN-ID')['requests'] == [], 'Unknown student reveals no history')
    public_data = history(' grad-001 ')['requests']
    check(len(public_data) == 1 and len(public_data[0]['steps']) == 8, 'Normalized Student ID with correct birthdate returns timeline')
    check(not any(secret in json.dumps(public_data) for secret in ['private-test-push-token','student@example.invalid','2000-01-02']), 'Student RPC omits sensitive contact and authentication fields')
    act(request, 'approve', 'saso', error='unavailable')
    act(request, 'verify', 'admin', error='active signatory')
    act(request, 'verify', 'registrar')
    check(visible(request, 'saso') and not visible(request, 'librarian'), 'Only current signatory can see verified request')
    for user in ['disabled','password-required']:
        check(not visible(request, user), f'{user} account cannot read requests')
        act(request, 'approve', user, error='active signatory')
    sql(f"update public.clearance_requests set status='completed' where id='{request}';", role='authenticated', actor=uid('saso'), error='permission denied')
    act(request, 'confirm', 'registrar', error='every signatory')
    flow = ['saso','librarian','accountant','department_head','campus_director','sco_president','ngp_coordinator','oc_alumni_coordinator']
    for office in flow:
        if office == 'department_head':
            check(not visible(request, 'wrong-head'), 'Department Head cannot see another department')
            act(request, 'approve', 'wrong-head', error='unavailable')
        act(request, 'approve', office, remarks='Checked')
        check(not visible(request, office), f'{office} loses access after their step advances')
    check(sql(f"select status from public.clearance_requests where id='{request}';") == 'awaiting_final_confirmation', 'Last signatory cannot complete the request')
    act(request, 'confirm', 'registrar')
    completed = history('GRAD-001')['requests'][0]
    check(completed['status'] == 'completed' and completed['completed_at'] is not None and completed['reference_code'] == result['reference_code'], 'Completed history remains accessible with reference and date')
    check(len(completed['history']) == 11, 'Submission, verification, eight approvals and confirmation all audited')
    sql(f"update public.audit_log set remarks='tampered' where request_id='{request}';", error='append-only')
    sql('truncate public.audit_log;', error='append-only')
    sql('truncate public.audit_log;', role='service_role', error='permission denied')
    sql(f"update public.audit_log set remarks='tampered' where request_id='{request}';", role='service_role', error='permission denied')
    sql('insert into public.audit_log default values;', role='authenticated', actor=uid('registrar'), error='permission denied')

    rejected = rpc('submit_clearance_request', submit('REJECT-001'))['request_id']
    act(rejected, 'reject', 'registrar', error='requires remarks')
    act(rejected, 'reject', 'registrar', 'Verify enrollment details')
    check(not resubmit(rejected, 'WRONG-ID')['accepted'], 'Resubmission requires matching credentials')
    check(resubmit(rejected, 'REJECT-001')['status'] == 'submitted', 'Verification rejection resumes at verification')
    act(rejected, 'verify', 'registrar')
    act(rejected, 'approve', 'accountant')
    act(rejected, 'reject', 'alumni_coordinator', 'Return your documents')
    rpc('submit_clearance_request', submit('REJECT-001'), error='could not be accepted')
    check(resubmit(rejected, 'REJECT-001')['status'] == 'in_progress', 'Signatory rejection resumes at that signatory')
    check(sql(f"select status from public.clearance_approvals where request_id='{rejected}' and step_order=1;") == 'approved', 'Earlier approvals survive resubmission')
    check(visible(rejected, 'alumni_coordinator'), 'Rejecting office receives the resubmitted request')
    act(rejected, 'approve', 'alumni_coordinator')
    act(rejected, 'approve', 'department_head')
    act(rejected, 'reject', 'registrar', 'Final correction needed')
    check(resubmit(rejected, 'REJECT-001')['status'] == 'awaiting_final_confirmation', 'Final rejection resumes at final confirmation')
    act(rejected, 'confirm', 'registrar')
    check('Return your documents' in json.dumps(history('REJECT-001')), 'Past rejection reason stays in student history after completion')

    # Real simultaneous database sessions exercise the locks and unique index.
    def race_submit(_):
        try:
            return rpc('submit_clearance_request', submit('RACE-001'))
        except AssertionError as error:
            if 'could not be accepted' not in str(error):
                raise
            return None
    with ThreadPoolExecutor(max_workers=2) as pool:
        outcomes = list(pool.map(race_submit, range(2)))
    check(sum(value is not None for value in outcomes) == 1, 'Concurrent submissions create only one active request')
    racing = next(value for value in outcomes if value)['request_id']
    act(racing, 'verify', 'registrar')

    def race_approve(_):
        try:
            return act(racing, 'approve', 'accountant')
        except AssertionError as error:
            if 'unavailable' not in str(error):
                raise
            return None
    with ThreadPoolExecutor(max_workers=2) as pool:
        outcomes = list(pool.map(race_approve, range(2)))
    check(sum(value is not None for value in outcomes) == 1, 'Concurrent approvals advance exactly once')
    check(sql(f"select current_step_order from public.clearance_requests where id='{racing}';") == '2', 'Concurrent approval never skips the next office')

    for number in range(21):
        response = history('THROTTLE-TEST', '1999-01-01')
    check(response.get('temporarily_unavailable') is True, 'Failed lookups persist and throttle after 20 attempts')
    sql("begin; update public.clearance_steps set step_order=case step_order when 4 then 5 when 5 then 4 else step_order end where student_type_code='graduating'; commit;", role='authenticated', actor=uid('admin'), error='immediately precede')
    sql("begin; delete from public.clearance_steps where student_type_code='alumni'; commit;", role='authenticated', actor=uid('admin'), error='consecutive steps')
    sql("begin; update public.clearance_steps set step_order=case step_order when 7 then 8 when 8 then 7 else step_order end where student_type_code='graduating'; commit;", role='authenticated', actor=uid('admin'), error='must end')
    # A valid configurable reorder leaves existing request snapshots untouched.
    sql("begin; update public.clearance_steps set step_order=case step_order when 1 then 2 when 2 then 1 else step_order end where student_type_code='graduating'; commit;", role='authenticated', actor=uid('admin'))
    check(sql(f"select position_name from public.clearance_approvals where request_id='{request}' and step_order=1;") == 'Head/SASO', 'Config edits preserve the existing routing snapshot')
    fresh = rpc('submit_clearance_request', submit('GRAD-002', 'graduating'))['request_id']
    check(sql(f"select position_name from public.clearance_approvals where request_id='{fresh}' and step_order=1;") == 'Librarian Designate', 'New requests use the updated configurable flow')

    # Reassignment uses the current profile, while audit rows keep the old actor.
    reassigned = rpc('submit_clearance_request', submit('REASSIGN-001'))['request_id']
    act(reassigned, 'verify', 'registrar')
    sql(f"update public.profiles set is_active=false where id='{uid('accountant')}';", role='authenticated', actor=uid('admin'))
    check(not visible(reassigned, 'accountant'), 'Admin deactivation removes pending-request access immediately')
    sql(f"update public.profiles set position_id='{positions['accountant']}' where id='{uid('librarian')}';", role='authenticated', actor=uid('admin'))
    check(visible(reassigned, 'librarian'), 'Reassigned staff receives the position queue')
    act(reassigned, 'approve', 'librarian')
    check(True, 'Reassigned staff can act while historical actor IDs are retained')
    # Phase 3: active status now goes through the Auth-aware Edge Function.
    sql((root / 'supabase/migrations/202610280002_staff_account_management.sql').read_text(encoding='utf-8'))
    check(sql("select has_column_privilege('authenticated','public.profiles','is_active','UPDATE');") == 'f',
          'Clients cannot bypass the Edge Function to toggle active status')
    sql(f"update public.profiles set is_active=true where id='{uid('accountant')}';", role='authenticated', actor=uid('admin'), error='permission denied')
    sql(f"update public.profiles set must_change_password=false where id='{uid('password-required')}';", role='authenticated', actor=uid('admin'), error='permission denied')
    sql(f"update public.profiles set is_active=true where id='{uid('accountant')}';", role='service_role')
    check(sql(f"select is_active from public.profiles where id='{uid('accountant')}';") == 't',
          'Trusted Edge Function service role can still manage account status')
    sql(f"update public.profiles set full_name='Updated staff name' where id='{uid('accountant')}';", role='authenticated', actor=uid('admin'))
    check(sql(f"select full_name from public.profiles where id='{uid('accountant')}';") == 'Updated staff name',
          'Other permitted Admin profile edits are preserved')
    sql((root / 'supabase/migrations/202610280003_password_recovery.sql').read_text(encoding='utf-8'))
    for method in ('recovery', 'invite'):
        recovery_claim = "SET request.jwt.claims = " + quote(json.dumps({'amr': [{'method': method}]})) + ';'
        for actor in ('admin', 'registrar', 'librarian'):
            check(sql(recovery_claim + 'select clearance_private.actor_role() is null;', role='authenticated', actor=uid(actor)) == 't',
                  f'{actor} {method} session cannot use role powers')
            check(sql(recovery_claim + 'select count(*) from public.clearance_requests;', role='authenticated', actor=uid(actor)) == '0',
                  f'{actor} {method} session cannot read requests')
            check(sql(recovery_claim + 'select count(*) from public.profiles;', role='authenticated', actor=uid(actor)) == '1',
                  f'{actor} {method} session can read only its own profile')
        sql(recovery_claim + f"select public.act_on_clearance_request('{fresh}', 'verify');", role='authenticated', actor=uid('registrar'), error='unavailable')
        check(sql(recovery_claim + f"update public.profiles set full_name='bad' where id='{uid('librarian')}' returning id;", role='authenticated', actor=uid('admin')) == '',
              f'{method} Admin session cannot edit staff profiles')
        sql(recovery_claim + f"update public.profiles set must_change_password=false where id='{uid('admin')}';", role='authenticated', actor=uid('admin'), error='permission denied')
    check(sql("SET request.jwt.claims = '{\"amr\":[\"recovery\"]}'; select clearance_private.actor_role() is null;", role='authenticated', actor=uid('admin')) == 't',
          'String AMR recovery entry is restricted too')
    check(sql("SET request.jwt.claims = '{\"amr\":[{\"method\":\"password\"}]}'; select clearance_private.actor_role();", role='authenticated', actor=uid('admin')) == 'admin',
          'Fresh password sign-in restores normal role access')
    act(fresh, 'verify', 'registrar')
    check(True, 'Normal Registrar can still verify after recovery migration')
    # Short references must coexist with real pre-migration references.
    legacy = rpc('submit_clearance_request', submit('LEGACY-REFERENCE'))
    previous_codes = sql("select jsonb_object_agg(id, reference_code) from public.clearance_requests;")
    previous_policies = sql("select jsonb_agg(row_to_json(p) order by schemaname,tablename,policyname) from pg_policies p;")
    short_migration = (root / 'supabase/migrations/202610300004_short_reference_codes.sql').read_text(encoding='utf-8')
    sql(short_migration)
    sql(short_migration)
    check(sql("select jsonb_object_agg(id, reference_code) from public.clearance_requests;") == previous_codes,
          'Migration and rerun preserve every existing reference exactly')
    check(sql("select jsonb_agg(row_to_json(p) order by schemaname,tablename,policyname) from pg_policies p;") == previous_policies,
          'Short references leave every RLS policy unchanged')
    check(sql("select bool_and(code ~ '^EVSU-[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{8}$') from (select clearance_private.generate_reference_code() code from generate_series(1, 1000)) candidates;") == 't',
          'Generator emits EVSU- plus eight characters without 0, O, 1 or I')
    for role in ('anon', 'authenticated'):
        sql('select clearance_private.generate_reference_code();', role=role, error='permission denied')
    sql('select reference_code from public.clearance_requests;', role='anon', error='permission denied')
    check(history('LEGACY-REFERENCE')['requests'][0]['reference_code'] == legacy['reference_code'],
          'Student history still returns the old long reference')
    act(legacy['request_id'], 'reject', 'registrar', 'Correct test details')
    check(resubmit(legacy['request_id'], 'LEGACY-REFERENCE')['reference_code'] == legacy['reference_code'],
          'Legacy resubmission keeps the original long reference')
    check(history('GRAD-001')['requests'][0]['reference_code'] == completed['reference_code'],
          'Previously completed requests remain accessible with their original reference')

    short = rpc('submit_clearance_request', submit('SHORT-REFERENCE'))
    check(re.fullmatch(r'EVSU-[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{8}', short['reference_code']) is not None,
          'Anonymous submission receives a database-generated short reference')
    rpc('submit_clearance_request', submit('SHORT-REFERENCE'), error='could not be accepted')
    check(history('SHORT-REFERENCE', '2000-01-03')['requests'] == [],
          'Short references do not bypass the birthdate check')
    check(history('SHORT-REFERENCE')['requests'][0]['reference_code'] == short['reference_code'],
          'Status RPC returns the exact new reference')
    act(short['request_id'], 'reject', 'registrar', 'Correct test details')
    check(resubmit(short['request_id'], 'SHORT-REFERENCE')['reference_code'] == short['reference_code'],
          'New-format resubmission does not regenerate the code')
    act(short['request_id'], 'verify', 'registrar')
    for office in ('accountant', 'alumni_coordinator', 'department_head'):
        act(short['request_id'], 'approve', office)
    act(short['request_id'], 'confirm', 'registrar')
    short_completed = history('SHORT-REFERENCE')['requests'][0]
    check(short_completed['status'] == 'completed' and short_completed['reference_code'] == short['reference_code'],
          'New-format reference survives all signatories and completion')

    # Force real conflicts instead of hoping random sampling encounters one.
    # These helper replacements exist only in the disposable test database.
    generator = sql("select pg_get_functiondef('clearance_private.generate_reference_code()'::regprocedure);")
    sql('create sequence clearance_private.reference_test_attempt;')
    sql(f"""
    create or replace function clearance_private.generate_reference_code()
    returns text language plpgsql volatile set search_path = '' as $$
    begin
      if nextval('clearance_private.reference_test_attempt') <= 2 then
        return {quote(short['reference_code'])};
      end if;
      return 'EVSU-22222222';
    end;
    $$;
    """)
    retried = rpc('submit_clearance_request', submit('REFERENCE-COLLISION'))
    check(retried['reference_code'] == 'EVSU-22222222' and
          sql('select last_value from clearance_private.reference_test_attempt;') == '3',
          'Two forced code collisions retry and create a new request on attempt three')
    check(sql(f"select count(*) from public.audit_log where request_id='{retried['request_id']}';") == '1',
          'Collision retries create only one submission audit event')
    sql(f"""
    create or replace function clearance_private.generate_reference_code()
    returns text language sql volatile set search_path = '' as $$ select {quote(short['reference_code'])}::text $$;
    """)
    rpc('submit_clearance_request', submit('REFERENCE-EXHAUSTED'), error='Could not allocate a reference code')
    check(sql("select count(*) from public.clearance_requests where student_id='REFERENCE-EXHAUSTED';") == '0',
          'Exhausted retries roll back without a partial request')

    # Both concurrent submissions first get the same candidate, then independent
    # fallback candidates. The unique index makes the losing INSERT retry.
    sql(f"""
    create or replace function clearance_private.generate_reference_code()
    returns text language plpgsql volatile set search_path = '' as $$
    begin
      if current_setting('evsu_test.generated', true) is distinct from 'yes' then
        perform set_config('evsu_test.generated', 'yes', true);
        perform pg_sleep(0.1);
        return 'EVSU-33333333';
      end if;
      return 'EVSU-44444444';
    end;
    $$;
    """)
    with ThreadPoolExecutor(max_workers=2) as pool:
        concurrent = list(pool.map(lambda n: rpc('submit_clearance_request', submit(f'REFERENCE-RACE-{n}')), range(2)))
    check(len({row['reference_code'] for row in concurrent}) == 2,
          'Concurrent conflicting candidates both submit successfully with different codes')
    check(sum(row['reference_code'] == 'EVSU-33333333' for row in concurrent) == 1,
          'Exactly one concurrent transaction claims the shared candidate')
    sql(generator)
    # Exercise the active-request restriction again with the new RPC installed.
    with ThreadPoolExecutor(max_workers=2) as pool:
        def short_race(_):
            try:
                return rpc('submit_clearance_request', submit('SHORT-ACTIVE-RACE'))
            except AssertionError as error:
                if 'could not be accepted' not in str(error):
                    raise
                return None
        active_outcomes = list(pool.map(short_race, range(2)))
    check(sum(row is not None for row in active_outcomes) == 1,
          'Short-code retries preserve one active request per student and term')
    check(sql("select count(*) from pg_tables where schemaname in ('public','clearance_private') and not rowsecurity;") == '0',
          'Every application table still has RLS enabled')
    sql((root / 'supabase/migrations/202610300005_registrar_verification.sql').read_text(encoding='utf-8'))
    check(True, 'Registrar verification migration applies after all existing migrations')

    def review(request_id, action, actor='registrar', remarks=None, role='authenticated', error=None):
        return rpc('review_submitted_clearance_request', dict(
            p_request_id=request_id, p_action=action, p_remarks=remarks),
            role=role, actor=uid(actor), error=error)

    # Restore staff assignments changed by earlier reassignment checks. Keep
    # the configured graduating reorder to prove routing comes from the DB.
    sql(f"update public.profiles set position_id='{positions['librarian']}' where id='{uid('librarian')}';")
    sql(f"update public.profiles set is_active=true where id='{uid('accountant')}';")
    for kind, category, office in [('graduating', None, 'librarian'),
                                    ('undergraduate', 'returnee', 'saso'),
                                    ('alumni', None, 'accountant')]:
        submitted = rpc('submit_clearance_request', submit(
            'REGISTRAR-' + kind, kind, p_undergraduate_category=category))['request_id']
        check(not visible(submitted, office), 'Signatories cannot see unverified ' + kind + ' requests')
        for actor in ('admin', 'accountant', 'disabled', 'password-required'):
            review(submitted, 'verify', actor=actor, error='active Registrar')
        review(submitted, 'verify', role='anon', error='permission denied')
        review(submitted, 'confirm', error='Choose Verify or Reject')
        check(review(submitted, 'verify')['status'] == 'in_progress', 'Registrar verifies ' + kind)
        check(visible(submitted, office), 'Configured first signatory receives ' + kind)
        review(submitted, 'reject', remarks='Stale review', error='no longer awaiting')
        check(sql(f"select count(*) from public.clearance_approvals where request_id='{submitted}' and status='pending';") == '1',
              'Only one configured signatory becomes pending')

    rejected = rpc('submit_clearance_request', submit('REGISTRAR-REJECT'))['request_id']
    review(rejected, 'reject', remarks='   ', error='requires remarks')
    recovery_claim = "SET request.jwt.claims = '{\"amr\":[{\"method\":\"recovery\"}]}';"
    sql(recovery_claim + f"select public.review_submitted_clearance_request('{rejected}', 'verify');",
        role='authenticated', actor=uid('registrar'), error='active Registrar')
    check(review(rejected, 'reject', remarks='Correct your email address')['status'] == 'rejected',
          'Registrar rejection succeeds with a reason')
    student_result = history('REGISTRAR-REJECT')['requests'][0]
    check(student_result['rejection_stage'] == 'verification' and
          student_result['rejection_remarks'] == 'Correct your email address',
          'Student status receives Registrar rejection stage and exact reason')
    event = student_result['history'][-1]
    check(event['action'] == 'rejected' and event['step_order'] is None,
          'Verification rejection history correctly identifies the Registrar')
    check(sql(f"select actor_id from public.audit_log where request_id='{rejected}' and action='rejected';") == uid('registrar'),
          'Audit records the Registrar identity')
    check(resubmit(rejected, 'REGISTRAR-REJECT')['status'] == 'submitted',
          'Rejected request resubmits into the Registrar queue')
    check(review(rejected, 'verify')['status'] == 'in_progress', 'Resubmission can be verified')

    racing = rpc('submit_clearance_request', submit('REGISTRAR-RACE'))['request_id']
    with ThreadPoolExecutor(max_workers=2) as pool:
        def race_review(action):
            try:
                return review(racing, action, remarks='Concurrent rejection')
            except AssertionError as error:
                if 'no longer awaiting' not in str(error):
                    raise
                return None
        outcomes = list(pool.map(race_review, ['verify', 'reject']))
    check(sum(outcome is not None for outcome in outcomes) == 1,
          'Concurrent Verify and Reject produce exactly one decision')
    sql((root / 'supabase/migrations/202610300006_staff_dashboard.sql').read_text(encoding='utf-8'))
    check(True, 'Staff dashboard migration applies after all previous migrations')

    def sign(request_id, step, action, actor='accountant', remarks=None, role='authenticated', error=None):
        return rpc('review_signatory_clearance_request', dict(
            p_request_id=request_id, p_step_order=step, p_action=action, p_remarks=remarks),
            role=role, actor=uid(actor), error=error)

    staff_request = rpc('submit_clearance_request', submit('STAFF-FLOW'))['request_id']
    sign(staff_request, 1, 'approve', error='no longer pending')
    review(staff_request, 'verify')
    for actor in ('admin', 'registrar', 'disabled', 'password-required'):
        sign(staff_request, 1, 'approve', actor=actor, error='active signatory')
    sign(staff_request, 1, 'approve', role='anon', error='permission denied')
    sign(staff_request, 1, 'confirm', error='Choose Approve or Reject')
    sign(staff_request, 2, 'approve', error='no longer pending')
    sign(staff_request, 1, 'reject', remarks='  ', error='requires remarks')
    sign(staff_request, 1, 'approve', remarks='x' * 2001, error='2000')
    sql(recovery_claim + f"select public.review_signatory_clearance_request('{staff_request}', 1, 'approve');",
        role='authenticated', actor=uid('accountant'), error='active signatory')
    check(sign(staff_request, 1, 'approve', remarks='  Account settled  ')['status'] == 'in_progress',
          'First approval advances to the next configured signatory')
    check(not visible(staff_request, 'accountant') and visible(staff_request, 'alumni_coordinator'),
          'Previous office loses access and next office gains it')
    sign(staff_request, 1, 'approve', error='no longer pending')
    sign(staff_request, 2, 'approve', actor='wrong-head', error='no longer pending')
    check(sign(staff_request, 2, 'reject', actor='alumni_coordinator', remarks='Return documents')['status'] == 'rejected',
          'Current signatory can reject with remarks')
    check(not visible(staff_request, 'alumni_coordinator'), 'Rejected requests leave the signatory queue')
    result = history('STAFF-FLOW')['requests'][0]
    check(result['rejection_remarks'] == 'Return documents' and result['rejection_stage'] == 'signatory',
          'Student sees the rejecting signatory remarks')
    check(result['steps'][0]['remarks'] == 'Account settled', 'Approval remarks saved and returned in student timeline')
    check(resubmit(staff_request, 'STAFF-FLOW')['status'] == 'in_progress' and visible(staff_request, 'alumni_coordinator'),
          'Resubmission returns to the rejecting step and preserves previous approvals')
    sign(staff_request, 2, 'approve', actor='alumni_coordinator')
    check(not visible(staff_request, 'wrong-head') and visible(staff_request, 'department_head'),
          'Department Head queue is restricted to the correct department')
    check(sign(staff_request, 3, 'approve', actor='department_head')['status'] == 'awaiting_final_confirmation',
          'Last signatory approval awaits Registrar final confirmation')
    result = history('STAFF-FLOW')['requests'][0]
    check(result['status'] == 'awaiting_final_confirmation' and result['completed_at'] is None
          and all(step['status'] == 'approved' for step in result['steps']),
          'Last approval does not complete clearance and all signatory steps are approved')
    check(sql(f"select count(*) from public.audit_log where request_id='{staff_request}' and action='approved';") == '3',
          'Every successful signatory approval is audited exactly once')
    sign(staff_request, 3, 'approve', actor='department_head', error='no longer pending')

    # Deliberately inconsistent server-side fixture: pointer at step 2 while an
    # earlier step is not approved. Both SELECT and action RPC must deny access.
    blocked = rpc('submit_clearance_request', submit('STAFF-EARLIER'))['request_id']
    review(blocked, 'verify')
    sql(f"update public.clearance_requests set current_step_order=2 where id='{blocked}';")
    sql(f"update public.clearance_approvals set status='pending' where request_id='{blocked}' and step_order=2;")
    check(not visible(blocked, 'alumni_coordinator'), 'Unapproved earlier step hides the request even with a later current pointer')
    sign(blocked, 2, 'approve', actor='alumni_coordinator', error='no longer pending')
    act(blocked, 'approve', 'alumni_coordinator', error='unavailable')
    check(sql(f"select count(*) from public.clearance_approvals where request_id='{blocked}';",
              role='authenticated', actor=uid('alumni_coordinator')) == '0',
          'Unapproved earlier steps also block direct access to approval rows')
    sql(f"update public.clearance_approvals set status='approved', acted_at=now(), acted_by='{uid('accountant')}' where request_id='{blocked}' and step_order=1;")
    check(visible(blocked, 'alumni_coordinator'), 'Request becomes visible after every earlier step is approved')

    # Two staff with the same position must not both decide the same step.
    sql(f"insert into auth.users values ('{uid('second-accountant')}');")
    sql(f"insert into public.profiles(id,full_name,email,role,position_id,is_active,must_change_password) values ('{uid('second-accountant')}', 'Second Accountant', 'second@example.invalid', 'staff', '{positions['accountant']}', true, false);")
    racing = rpc('submit_clearance_request', submit('STAFF-RACE'))['request_id']
    review(racing, 'verify')
    with ThreadPoolExecutor(max_workers=2) as pool:
        def race_sign(actor):
            try:
                return sign(racing, 1, 'approve', actor=actor)
            except AssertionError as error:
                if 'no longer pending' not in str(error):
                    raise
                return None
        outcomes = list(pool.map(race_sign, ['accountant', 'second-accountant']))
    check(sum(outcome is not None for outcome in outcomes) == 1,
          'Concurrent signatories at the same position approve exactly once')
    check(sql(f"select current_step_order from public.clearance_requests where id='{racing}';") == '2',
          'Concurrent approvals never skip the next signatory')
    sql((root / 'supabase/migrations/202610300007_registrar_final_confirmation.sql').read_text(encoding='utf-8'))
    check(True, 'Registrar final confirmation migration applies after all previous migrations')

    def final_queue(page=0, actor='registrar', role='authenticated', error=None):
        return rpc('list_registrar_final_requests', dict(p_page=page),
                   role=role, actor=uid(actor), error=error)

    def complete(request_id, actor='registrar', role='authenticated', error=None):
        return rpc('confirm_clearance_completion', dict(p_request_id=request_id),
                   role=role, actor=uid(actor), error=error)

    for actor in ('admin', 'accountant', 'disabled', 'password-required', 'unprovisioned'):
        final_queue(actor=actor, error='active Registrar')
        complete(staff_request, actor=actor, error='active Registrar')
    final_queue(role='anon', error='permission denied')
    complete(staff_request, role='anon', error='permission denied')
    final_queue(page=-1, error='valid request page')
    final_queue(page=None, error='valid request page')
    final_queue(page=100001, error='valid request page')
    sql(recovery_claim + 'select public.list_registrar_final_requests(0);',
        role='authenticated', actor=uid('registrar'), error='active Registrar')
    sql(recovery_claim + f"select public.confirm_clearance_completion('{staff_request}');",
        role='authenticated', actor=uid('registrar'), error='active Registrar')

    queue = final_queue()
    check(staff_request in {row['id'] for row in queue}, 'Fully approved request appears in final Registrar queue')
    check(racing not in {row['id'] for row in queue}, 'In-progress request is excluded from final queue')
    row = next(row for row in queue if row['id'] == staff_request)
    check(row['approval_count'] == 3 and row['programs']['name'] == 'Test Program A',
          'Final queue includes approval count and program without ambiguous embedded joins')
    check(not any(key in json.dumps(queue) for key in ('birthdate', 'device_push_token', 'actor_id')),
          'Final queue omits unnecessary identity credentials and push tokens')
    complete(racing, error='not ready')
    complete(uid('missing'), error='not ready')

    # State labels alone must not qualify an unfinished request for completion.
    unfinished = rpc('submit_clearance_request', submit('FINAL-UNFINISHED'))['request_id']
    review(unfinished, 'verify')
    sql(f"update public.clearance_requests set current_step_order=null, status='awaiting_final_confirmation' where id='{unfinished}';")
    check(unfinished not in {row['id'] for row in final_queue()}, 'Final queue excludes a request with unfinished approvals even if its status is wrong')
    complete(unfinished, error='not ready')
    sql(f"delete from public.clearance_approvals where request_id='{unfinished}';")
    check(unfinished not in {row['id'] for row in final_queue()}, 'A request with no signatory snapshot cannot qualify for final review')
    complete(unfinished, error='not ready')

    completed = complete(staff_request)
    result = history('STAFF-FLOW')['requests'][0]
    check(completed['status'] == result['status'] == 'completed'
          and completed['completed_at'] == result['completed_at'] and result['completed_at'] is not None,
          'Completion returns the exact saved timestamp shown in student status')
    check(staff_request not in {row['id'] for row in final_queue()}, 'Completed request leaves the final review queue')
    check(sql(f"select completed_by from public.clearance_requests where id='{staff_request}';") == uid('registrar'),
          'Completion records the Registrar identity')
    check(sql(f"select count(*) from public.audit_log where request_id='{staff_request}' and action='confirmed' and actor_id='{uid('registrar')}';") == '1',
          'Final confirmation creates one audit event')
    complete(staff_request, error='not ready')
    check(history('STAFF-FLOW')['requests'][0]['completed_at'] == completed['completed_at'],
          'Duplicate confirmation preserves the original completion date')

    # Concurrent Registrar confirmations must save only one completion event.
    final_race = rpc('submit_clearance_request', submit('FINAL-RACE'))['request_id']
    review(final_race, 'verify')
    for step, actor in [(1, 'accountant'), (2, 'alumni_coordinator'), (3, 'department_head')]:
        sign(final_race, step, 'approve', actor=actor)
    with ThreadPoolExecutor(max_workers=2) as pool:
        def race_complete(_):
            try:
                return complete(final_race)
            except AssertionError as error:
                if 'not ready' not in str(error):
                    raise
                return None
        outcomes = list(pool.map(race_complete, range(2)))
    check(sum(outcome is not None for outcome in outcomes) == 1, 'Concurrent confirmations complete a clearance exactly once')
    check(sql(f"select count(*) from public.audit_log where request_id='{final_race}' and action='confirmed';") == '1',
          'Concurrent confirmation produces exactly one audit record')
    check(sql("select count(*) from pg_tables where schemaname in ('public','clearance_private') and not rowsecurity;") == '0',
          'Every table retains RLS after the final confirmation migration')
    # Executive analytics use invoker views and return aggregates only.
    sql((root / 'supabase/migrations/202610310008_executive_analytics.sql').read_text(encoding='utf-8'))
    analytics_views = ['analytics_terms', 'analytics_program_counts', 'analytics_reasons', 'analytics_destinations']
    for view in analytics_views:
        sql(f'select * from public.{view};', role='anon', error='permission denied')
        for actor in ('accountant', 'disabled', 'password-required'):
            check(sql(f'select count(*) from public.{view};', role='authenticated', actor=uid(actor)) == '0',
                  f'{view} hides all aggregates from {actor}')
        for actor in ('admin', 'registrar'):
            check(sql(recovery_claim + f'select count(*) from public.{view};', role='authenticated', actor=uid(actor)) == '0',
                  f'{view} blocks {actor} password recovery sessions')
        check(sql(f"select reloptions::text from pg_class where oid='public.{view}'::regclass;") == '{security_invoker=true,security_barrier=true}',
              f'{view} preserves RLS with a security barrier')

    sql(f"""insert into public.academic_terms(id,code,name,starts_on,ends_on,accepts_requests)
      values ('{uid('analytics-term')}', 'ANALYTICS', 'Analytics Test Term', '2027-01-01', '2027-06-01', true);""")
    analytics_shift = None
    for index, category in enumerate(['shiftee', 'shiftee', 'transferee']):
        result = rpc('submit_clearance_request', submit(f'ANALYTICS-{index}', 'undergraduate',
            p_academic_term_id=uid('analytics-term'), p_undergraduate_category=category,
            p_reason_id=reasons['financial'] if index < 2 else reasons['other'],
            p_other_reason=None if index < 2 else 'Private survey answer',
            p_destination_program_id=uid('program-b') if category == 'shiftee' else None))
        if index == 0:
            analytics_shift = result['request_id']
    review(analytics_shift, 'reject', remarks='Correct details')
    resubmit(analytics_shift, 'ANALYTICS-0', p_reason_id=reasons['financial'], p_destination_program_id=uid('program-b'))
    for actor in ('admin', 'registrar'):
        term_filter = f"where academic_term_id='{uid('analytics-term')}'"
        check(sql(f'select shiftees || \'|\' || transferees from public.analytics_terms {term_filter};', role='authenticated', actor=uid(actor)) == '2|1',
              f'{actor} sees exact term totals without double-counting resubmission')
        check(sql(f'select shiftees || \'|\' || transferees from public.analytics_program_counts {term_filter};', role='authenticated', actor=uid(actor)) == '2|1',
              f'{actor} sees program counts filtered to the selected term')
        check(sql(f'select sum(request_count) from public.analytics_reasons {term_filter};', role='authenticated', actor=uid(actor)) == '3',
              f'{actor} sees one reason per request')
        check(sql(f'select source_code || \'|\' || destination_code || \'|\' || request_count from public.analytics_destinations {term_filter};', role='authenticated', actor=uid(actor)) == 'TEST-A1|TEST-B1|2',
              f'{actor} sees only shiftee destination mappings')
        check(sql(f"select shiftees + transferees from public.analytics_terms where academic_term_id='{uid('closed-term')}';", role='authenticated', actor=uid(actor)) == '0',
              f'{actor} can select terms with no requests')
    for column in ('is_active', 'must_change_password'):
        disabled_value = 'false' if column == 'is_active' else 'true'
        restored_value = 'true' if column == 'is_active' else 'false'
        sql(f"update public.profiles set {column}={disabled_value} where id='{uid('admin')}';")
        for view in analytics_views:
            check(sql(f'select count(*) from public.{view};', role='authenticated', actor=uid('admin')) == '0',
                  f'{view} blocks executive access when {column}={disabled_value}')
        sql(f"update public.profiles set {column}={restored_value} where id='{uid('admin')}';")
    # Legacy fixtures are created BEFORE applying the timestamp migration.
    legacy_pending = rpc('submit_clearance_request', submit('TIME-OLD-PENDING'))['request_id']
    review(legacy_pending, 'verify')
    legacy_rejected = rpc('submit_clearance_request', submit('TIME-OLD-REJECTED'))['request_id']
    review(legacy_rejected, 'verify')
    sign(legacy_rejected, 1, 'reject', remarks='Correct test details')
    legacy_reopened = rpc('submit_clearance_request', submit('TIME-OLD-REOPENED'))['request_id']
    review(legacy_reopened, 'verify')
    sign(legacy_reopened, 1, 'approve')
    sign(legacy_reopened, 2, 'reject', actor='alumni_coordinator', remarks='Correct test details')
    resubmit(legacy_reopened, 'TIME-OLD-REOPENED')

    # Simulate legacy rows with no activation audit: one has a saved verification
    # timestamp, the other has no reliable activation evidence at all.
    legacy_fallback = rpc('submit_clearance_request', submit('TIME-OLD-FALLBACK'))['request_id']
    sql(f"""update public.clearance_requests set status='in_progress',
      registrar_verified_at='2026-01-02T00:00:00Z', registrar_verified_by='{uid('registrar')}'
      where id='{legacy_fallback}';
      update public.clearance_approvals set status='pending' where request_id='{legacy_fallback}' and step_order=1;""")
    legacy_unknown = rpc('submit_clearance_request', submit('TIME-OLD-UNKNOWN'))['request_id']
    sql(f"""update public.clearance_requests set status='rejected', rejection_stage='signatory',
      rejection_remarks='Legacy missing activation history' where id='{legacy_unknown}';
      update public.clearance_approvals set status='rejected', acted_at=now(), acted_by='{uid('accountant')}',
      remarks='Legacy missing activation history' where request_id='{legacy_unknown}' and step_order=1;""")

    def security_snapshot():
        return sql("""select jsonb_build_object(
          'policies', (select jsonb_agg(to_jsonb(p) order by schemaname, tablename, policyname)
            from pg_policies p where schemaname in ('public','clearance_private')),
          'tables', (select jsonb_agg(jsonb_build_array(oid, relrowsecurity, relforcerowsecurity, relacl) order by oid)
            from pg_class where relnamespace in ('public'::regnamespace, 'clearance_private'::regnamespace) and relkind='r'),
          'functions', (select jsonb_agg(jsonb_build_array(oid, proacl) order by oid)
            from pg_proc where pronamespace in ('public'::regnamespace, 'clearance_private'::regnamespace))
        );""")

    def approval_snapshot():
        return sql("select jsonb_agg(to_jsonb(a) - 'became_actionable_at' order by id) from public.clearance_approvals a;")

    security_before = security_snapshot()
    approvals_before = approval_snapshot()
    audit_before = sql('select jsonb_agg(to_jsonb(l) order by id) from public.audit_log l;')
    timestamp_migration = (root / 'supabase/migrations/202610310009_approval_timestamps.sql').read_text(encoding='utf-8')
    sql(timestamp_migration)
    check(security_snapshot() == security_before, 'Timestamp migration preserves every RLS policy, RLS flag, and table/function grant')
    check(approval_snapshot() == approvals_before, 'Backfill preserves existing decisions, actors, remarks, and acted_at timestamps')
    check(sql('select jsonb_agg(to_jsonb(l) order by id) from public.audit_log l;') == audit_before,
          'Backfill leaves immutable audit history unchanged')

    def timing(request_id, step):
        return json.loads(sql(f"select json_build_object('status',status,'start',became_actionable_at,'end',acted_at) from public.clearance_approvals where request_id='{request_id}' and step_order={step};"))

    for request_id in (legacy_pending, legacy_rejected):
        check(sql(f"""select a.became_actionable_at = l.occurred_at
          from public.clearance_approvals a join public.audit_log l on l.request_id=a.request_id and l.action='verified'
          where a.request_id='{request_id}' and a.step_order=1;""") == 't',
              'Backfill obtains first-step activation from verification audit')
    check(sql(f"""select a.became_actionable_at = l.occurred_at
      from public.clearance_approvals a join public.audit_log l on l.request_id=a.request_id and l.action='approved' and l.step_order=1
      where a.request_id='{legacy_reopened}' and a.step_order=2;""") == 't',
          'Backfill uses previous approval, not rejection or resubmission time')
    check(timing(legacy_reopened, 2)['end'] is None, 'Backfill does not resurrect an old rejection as the pending step decision')
    check(timing(legacy_fallback, 1)['start'] is not None, 'Backfill falls back to the saved verification timestamp when audit is absent')
    check(timing(legacy_unknown, 1)['start'] is None, 'Backfill leaves genuinely unknown activation times NULL')
    check(sql("select count(*) from public.clearance_approvals where status='not_reached' and became_actionable_at is not null;") == '0',
          'Backfill leaves unreached steps without an activation timestamp')
    check(sql("select count(*) from public.clearance_approvals where became_actionable_at > acted_at;") == '0',
          'Backfill avoids negative durations from legacy transaction/audit clock differences')
    completed_timing = sql(f"select jsonb_agg(to_jsonb(a) order by step_order) from public.clearance_approvals a where request_id='{final_race}';")
    sql(timestamp_migration)
    check(sql(f"select jsonb_agg(to_jsonb(a) order by step_order) from public.clearance_approvals a where request_id='{final_race}';") == completed_timing,
          'Rerunning migration preserves completed request timestamps')

    fresh_timing = rpc('submit_clearance_request', submit('TIME-NEW'))['request_id']
    check(all(timing(fresh_timing, step)['start'] is None and timing(fresh_timing, step)['end'] is None for step in (1, 2, 3)),
          'New unverified requests have no signatory timestamps')
    review(fresh_timing, 'reject', remarks='Verify student details')
    check(timing(fresh_timing, 1)['start'] is None and timing(fresh_timing, 1)['end'] is None,
          'Registrar rejection before verification does not timestamp a signatory')
    resubmit(fresh_timing, 'TIME-NEW')
    review(fresh_timing, 'verify')
    first = timing(fresh_timing, 1)
    check(first['start'] is not None and first['end'] is None and timing(fresh_timing, 2)['start'] is None,
          'Verification activates exactly the first signatory')
    check(sql(f"""select a.became_actionable_at=r.registrar_verified_at and a.became_actionable_at=l.occurred_at
      from public.clearance_approvals a join public.clearance_requests r on r.id=a.request_id
      join public.audit_log l on l.request_id=r.id and l.action='verified'
      where r.id='{fresh_timing}' and a.step_order=1;""") == 't',
          'Verification, first activation, and audit share one server timestamp')
    sign(fresh_timing, 1, 'approve')
    first_approved, second = timing(fresh_timing, 1), timing(fresh_timing, 2)
    check(first_approved['start'] == first['start'] and first_approved['end'] == second['start'] and second['end'] is None,
          'Approval records acted_at and activates the next step at the exact same instant')
    sign(fresh_timing, 2, 'reject', actor='alumni_coordinator', remarks='Correct your details')
    rejected_timing = timing(fresh_timing, 2)
    check(rejected_timing['start'] == second['start'] and rejected_timing['end'] is not None and timing(fresh_timing, 3)['start'] is None,
          'Rejection records acted_at without activating the next step')
    resubmit(fresh_timing, 'TIME-NEW')
    check(timing(fresh_timing, 2)['start'] == second['start'] and timing(fresh_timing, 2)['end'] is None and timing(fresh_timing, 1) == first_approved,
          'Resubmission preserves first activation and earlier decisions, clearing only the reopened decision')
    sign(fresh_timing, 2, 'approve', actor='alumni_coordinator')
    sign(fresh_timing, 3, 'approve', actor='department_head')
    before_final = [timing(fresh_timing, step) for step in (1, 2, 3)]
    act(fresh_timing, 'reject', 'registrar', 'Final correction')
    resubmit(fresh_timing, 'TIME-NEW')
    complete(fresh_timing)
    check([timing(fresh_timing, step) for step in (1, 2, 3)] == before_final,
          'Final rejection, resubmission, and completion preserve all signatory timestamps')
    sql(f"update public.clearance_approvals set became_actionable_at=now() where request_id='{fresh_timing}';", role='anon', error='permission denied')
    sql(f"update public.clearance_approvals set acted_at=now() where request_id='{fresh_timing}';", role='authenticated', actor=uid('admin'), error='permission denied')
    check(security_snapshot() == security_before, 'Workflow testing and rerun leave access controls unchanged')
    # Notification tests use an Auth session stub; no HTTP or real recipients.
    sql('''create table auth.sessions (
      id uuid primary key, user_id uuid not null references auth.users(id),
      created_at timestamptz not null default now(), updated_at timestamptz default now());''')
    sql((root / 'supabase/migrations/202611010010_notifications.sql').read_text(encoding='utf-8'))
    check(sql("select count(*) from pg_tables where schemaname in ('public','clearance_private') and not rowsecurity;") == '0',
          'Notification tables have RLS enabled')
    for role in ('anon', 'authenticated'):
        sql('select * from public.notification_log;', role=role, actor=uid('admin'), error='permission denied')
        sql('select * from public.staff_push_tokens;', role=role, actor=uid('admin'), error='permission denied')
        sql('select public.claim_notifications(true);', role=role, error='permission denied')
        sql('select public.has_pending_clearance(null);', role=role, error='permission denied')
        sql('select public.finish_notification(null,null,\'sent\');', role=role, error='permission denied')

    session_id = uid('notification-session')
    sql(f"insert into auth.sessions(id,user_id) values ('{session_id}','{uid('accountant')}');")
    check(sql(f"select count(*) from public.notification_log where deduplication_key='login:{session_id}:email';") == '1',
          'Real Auth session queues a login email before any device registration')
    sql(f"update auth.sessions set updated_at=now() where id='{session_id}';")
    check(sql("select count(*) from public.notification_log where notification_type='login_alert';") == '1',
          'Session refresh does not create another login alert')

    def register_device(token, actor='accountant', session=session_id, old=None):
        sql(f"set request.jwt.claims = '{json.dumps({'session_id': session})}'; "
            f"select public.register_staff_push_token({quote(token)},{quote(old)});",
            role='authenticated', actor=uid(actor))

    register_device('staff-token')
    register_device('staff-token')
    check(sql("select count(*) from public.notification_log where notification_type='login_alert' and channel='push';") == '1',
          'First-device login push is backfilled exactly once')
    sql("select public.register_staff_push_token('forged');", role='authenticated', actor=uid('accountant'), error='active staff session')
    disabled_session = uid('disabled-session')
    sql(f"insert into auth.sessions(id,user_id) values ('{disabled_session}','{uid('disabled')}');")
    check(sql(f"select count(*) from public.notification_log where profile_id='{uid('disabled')}';") == '0',
          'Inactive accounts never queue login messages')
    register_device('rotated-token', old='staff-token')
    check(sql("select count(*) from public.staff_push_tokens where token='staff-token';") == '0',
          'Token refresh removes the old device registration')

    notification_request = rpc('submit_clearance_request', submit('NOTIFY-NEW'))['request_id']
    check(sql(f"select count(*) from public.notification_log where request_id='{notification_request}';") == '0',
          'Submission itself does not send unsolicited extra status notifications')
    review(notification_request, 'verify')
    sign(notification_request, 1, 'approve')
    sign(notification_request, 2, 'reject', actor='alumni_coordinator', remarks='Private rejection details')
    check(sql(f"select count(*) from public.notification_log where request_id='{notification_request}';") == '6',
          'Verification, intermediate approval, and rejection each queue email plus push')
    check(sql(f"select count(*) from public.notification_log where request_id='{notification_request}' and body like '%Private rejection%';") == '0',
          'Lock-screen payloads exclude private rejection remarks')
    resubmit(notification_request, 'NOTIFY-NEW', p_device_push_token='replacement-student-token')
    sign(notification_request, 2, 'approve', actor='alumni_coordinator')
    sign(notification_request, 3, 'approve', actor='department_head')
    complete(notification_request)
    check(sql(f"select count(*) from public.notification_log where request_id='{notification_request}' and title='Clearance completed';") == '2',
          'Final confirmation queues distinct completion email and push')
    check(sql(f"select count(*) from public.notification_log where request_id='{notification_request}';") == '14',
          'Resubmission resumes notifications without losing later approvals')
    sql("select public.update_student_push_token('NOTIFY-NEW','1999-01-01','wrong-token');", role='anon')
    check(sql(f"select device_push_token from public.clearance_requests where id='{notification_request}';") == 'replacement-student-token',
          'Wrong student birthdate cannot replace a device token')
    sql("select public.update_student_push_token('NOTIFY-NEW','2000-01-02','current-student-token');", role='anon')
    check(sql(f"select device_push_token from public.clearance_requests where id='{notification_request}';") == 'current-student-token',
          'Credential-checked student token refresh supports completed requests')

    reminder_request = rpc('submit_clearance_request', submit('NOTIFY-DAILY'))['request_id']
    review(reminder_request, 'verify')
    sql('select clearance_private.queue_daily_reminders();')
    first_daily_count = sql("select count(*) from public.notification_log where notification_type='pending_reminder';")
    sql('select clearance_private.queue_daily_reminders();')
    check(sql("select count(*) from public.notification_log where notification_type='pending_reminder';") == first_daily_count,
          'Daily job rerun does not duplicate the same recipient/day/channel')
    check(sql(f"select count(*) from public.notification_log where notification_type='pending_reminder' and profile_id='{uid('accountant')}';") == '2',
          'Current signatory receives daily reminder by email and registered push')
    check(sql(f"select public.has_pending_clearance('{uid('accountant')}');", role='service_role') == 't',
          'Worker can recheck actionable requests before delivery')
    check(sql(f"select public.has_pending_clearance('{uid('wrong-head')}');", role='service_role') == 'f',
          'Worker recheck excludes a different department')
    check(sql(f"select count(*) from public.notification_log where notification_type='pending_reminder' and profile_id in ('{uid('disabled')}','{uid('password-required')}','{uid('wrong-head')}','{uid('registrar')}');") == '0',
          'Daily reminders exclude disabled, password-setup, wrong-department and Registrar accounts')
    check(sql("""select count(*) from public.notification_log n where notification_type='pending_reminder'
      and not exists (select 1 from public.profiles p join public.clearance_approvals a on a.position_id=p.position_id
        join public.clearance_requests r on r.id=a.request_id where p.id=n.profile_id
        and r.status='in_progress' and r.current_step_order=a.step_order and a.status='pending'
        and (not a.is_department_scoped or p.department_id=r.department_id));""") == '0',
          'Every reminded account actually has a current actionable step')

    claimed = json.loads(sql('select coalesce(json_agg(n),\'[]\') from public.claim_notifications(true) n;', role='service_role'))
    check(len(claimed) > 0 and all(row['notification_type'] == 'login_alert' for row in claimed),
          'Login worker claims only login events')
    check(sql('select count(*) from public.claim_notifications(true);', role='service_role') == '0',
          'Overlapping worker cannot claim leased messages')
    delivery = claimed[0]
    sql(f"select public.finish_notification('{delivery['id']}','{uid('wrong-lease')}','sent');", role='service_role')
    check(sql(f"select status from public.notification_log where id='{delivery['id']}';") == 'queued',
          'Stale worker cannot finish another worker lease')
    sql(f"select public.finish_notification('{delivery['id']}','{delivery['lease_id']}','retry','email_http_429');", role='service_role')
    check(sql(f"select status='queued' and available_at>now() and lease_id is null from public.notification_log where id='{delivery['id']}';") == 't',
          'Transient delivery error schedules a delayed retry')
    sql(f"update public.notification_log set available_at=now()-interval '1 minute' where id='{delivery['id']}';")
    retry = json.loads(sql('select json_agg(n) from public.claim_notifications(true) n;', role='service_role'))[0]
    sql(f"select public.finish_notification('{retry['id']}','{retry['lease_id']}','sent');", role='service_role')
    check(sql(f"select status='sent' and sent_at is not null from public.notification_log where id='{retry['id']}';") == 't',
          'Successful retry records delivery without requeuing it')
    sql("update public.notification_log set attempt_count=6,lease_until=now()-interval '1 minute' where status='queued' and notification_type='login_alert';")
    sql('select public.claim_notifications(true);', role='service_role')
    check(sql("select count(*) from public.notification_log where status='queued' and notification_type='login_alert';") == '0',
          'Crashed final attempt becomes failed instead of remaining stuck forever')
    sql(f"delete from auth.sessions where id='{session_id}';")
    check(sql(f"select count(*) from public.staff_push_tokens where profile_id='{uid('accountant')}';") == '0',
          'Auth session deletion removes device registration on sign-out')
    sql("update public.notification_log set created_at=now()-interval '2 days' where notification_type='pending_reminder';")
    sql('select public.claim_notifications(false);', role='service_role')
    check(sql("select count(*) from public.notification_log where notification_type='pending_reminder' and status<>'failed';") == '0',
          'Delayed daily reminders expire rather than sending again on a later day')
    # Request recovery and position handover: exercise the final installed API.
    recovery_migration = (root / 'supabase/migrations/202611020011_request_recovery_and_reassignment.sql').read_text(encoding='utf-8')
    sql(recovery_migration)
    sql(recovery_migration)
    check(sql("select count(*) from pg_tables where schemaname in ('public','clearance_private') and not rowsecurity;") == '0',
          'Recovery and reassignment retain RLS on every table')
    sql("select public.reassign_position(null,null,null);", role='anon', error='permission denied')
    for actor in ('registrar', 'accountant', 'disabled', 'password-required'):
        rpc('reassign_position', dict(p_position_id=positions['accountant'], p_staff_id=uid('saso')),
            role='authenticated', actor=uid(actor), error='active Admin')
    sql(f"update public.profiles set position_id=null where id='{uid('accountant')}';",
        role='authenticated', actor=uid('admin'), error='permission denied')

    for method in ('recovery', 'invite'):
        claim = "SET request.jwt.claims = " + quote(json.dumps({'amr': [{'method': method}]})) + ';'
        sql(claim + f"select public.reassign_position('{positions['accountant']}','{uid('saso')}',null);",
            role='authenticated', actor=uid('admin'), error='active Admin')

    def handover(position, staff, department=None, error=None):
        return sql(f"select public.reassign_position('{positions[position]}','{uid(staff)}',{quote(uid(department) if department else None)});",
                   role='authenticated', actor=uid('admin'), error=error)

    handover('department_head', 'saso', error='active department')
    handover('accountant', 'saso', 'dept-a', error='whole campus')
    for target in ('admin', 'registrar', 'disabled', 'password-required'):
        handover('accountant', target, error='active signatory')
    recovery = rpc('submit_clearance_request', submit('RECOVERY-FINAL'))['request_id']
    review(recovery, 'reject', remarks='Correct name')
    check(not resubmit(recovery, 'RECOVERY-FINAL', p_birthdate='1999-01-01')['accepted'],
          'Wrong birthdate cannot resubmit an existing request')
    rpc('submit_clearance_request', submit('RECOVERY-FINAL'), error='Submission could not be accepted')
    check(resubmit(recovery, 'RECOVERY-FINAL')['status'] == 'submitted', 'Verification resubmission returns to Registrar')
    check(not resubmit(recovery, 'RECOVERY-FINAL')['accepted'], 'Repeated resubmission cannot reopen a pending request')
    review(recovery, 'verify')
    audit_count = sql(f"select count(*) from public.audit_log where request_id='{recovery}';")
    handover('accountant', 'saso')
    check(visible(recovery, 'saso') and not visible(recovery, 'accountant') and not visible(recovery, 'second-accountant'),
          'Handover removes every previous campus holder and immediately routes pending work to replacement')
    act(recovery, 'approve', 'accountant', error='Request unavailable')
    check(sql(f"select count(*) from public.audit_log where request_id='{recovery}';") == audit_count,
          'Handover and denied actions do not invent clearance decisions')
    sign(recovery, 1, 'approve', actor='saso', remarks='Office checked')
    sign(recovery, 2, 'reject', actor='alumni_coordinator', remarks='Return book')
    earlier = sql(f"select to_jsonb(a) from public.clearance_approvals a where request_id='{recovery}' and step_order=1;")
    check(resubmit(recovery, 'RECOVERY-FINAL')['status'] == 'in_progress', 'Signatory resubmission reopens rejecting step')
    check(sql(f"select to_jsonb(a) from public.clearance_approvals a where request_id='{recovery}' and step_order=1;") == earlier,
          'Resubmission preserves earlier actor, remarks, and timestamps exactly')
    sign(recovery, 2, 'approve', actor='alumni_coordinator')
    handover('department_head', 'librarian', 'dept-a')
    check(sql(f"select position_id from public.profiles where id='{uid('wrong-head')}';") == positions['department_head'],
          'Department handover preserves the other department head')
    check(visible(recovery, 'librarian') and not visible(recovery, 'department_head') and not visible(recovery, 'wrong-head'),
          'Department handover gives access only to the selected department replacement')
    sign(recovery, 3, 'approve', actor='librarian')
    act(recovery, 'reject', 'registrar', 'Final correction')
    check(resubmit(recovery, 'RECOVERY-FINAL')['status'] == 'awaiting_final_confirmation', 'Final resubmission preserves all signatory approvals')

    # Force an audit failure: the decision must roll back in the same transaction.
    sql("""create function clearance_private.test_fail_audit() returns trigger language plpgsql as $$
      begin raise exception 'Test audit unavailable'; end; $$;
      create trigger test_fail_audit before insert on public.audit_log
      for each row execute function clearance_private.test_fail_audit();""")
    complete(recovery, error='Test audit unavailable')
    check(sql(f"select status from public.clearance_requests where id='{recovery}';") == 'awaiting_final_confirmation',
          'Audit failure rolls back clearance confirmation')
    sql('drop trigger test_fail_audit on public.audit_log; drop function clearance_private.test_fail_audit();')
    complete(recovery)
    events = json.loads(sql(f"select json_agg(l order by occurred_at) from public.audit_log l where request_id='{recovery}' and actor_id is not null;"))
    check([e['action'] for e in events] == ['rejected','verified','approved','rejected','approved','approved','rejected','confirmed'],
          'Every successful verify/approve/reject/confirm writes exactly one audit row')
    check(all(e['actor_id'] and e['actor_role'] in ('staff','registrar') and e['occurred_at'] for e in events)
          and events[0]['remarks'] == 'Correct name' and events[2]['remarks'] == 'Office checked',
          'Audit rows retain who, what, when, and supplied remarks')
    saved = history('RECOVERY-FINAL')['requests'][0]
    check(saved['program_id'] == uid('program-a') and all('actor_role' in e for e in saved['history']),
          'Student history includes fixed origin program and role labels, without staff names')
    check(not resubmit(recovery, 'RECOVERY-FINAL')['accepted'], 'Completed requests cannot be resubmitted')
    check(sql(f"select acted_by from public.clearance_approvals where request_id='{recovery}' and step_order=1;") == uid('saso'),
          'Historical approval retains its original actor after position handovers')
    # Audit regression: RLS allowed a whole pending row, including the token.
    check(sql(f"select coalesce(device_push_token, 'readable-null') from public.clearance_requests where id='{recovery}';",
              role='authenticated', actor=uid('registrar')) != '',
          'Reproduced pre-fix access to a student device token')
    hardening = (root / 'supabase/migrations/202611030012_audit_hardening.sql').read_text(encoding='utf-8')
    sql(hardening)
    sql(hardening)
    for actor in ('admin', 'registrar', 'saso'):
        for private_column in ('device_push_token', 'birthdate', 'email'):
            sql(f'select {private_column} from public.clearance_requests;',
                role='authenticated', actor=uid(actor), error='permission denied')
        act(recovery, 'confirm', actor, error='permission denied')
    for actor in ('admin', 'saso', 'disabled', 'password-required'):
        sql('select public.list_registrar_verification_requests(0);',
            role='authenticated', actor=uid(actor), error='active Registrar')
    check(sql("select count(*) from pg_tables where schemaname in ('public','clearance_private') and not rowsecurity;") == '0',
          'All application tables still have RLS after hardening')
    check(sql('select count(*) from public.analytics_program_counts;', role='authenticated', actor=uid('admin')) != '0',
          'Column protection preserves authorized analytics views')
    sql('select * from public.clearance_requests;', role='anon', error='permission denied')
    sql('select public.reject_reviewed_clearance_request(null,null,null,null);', role='anon', error='permission denied')
    sql("select public.reject_reviewed_clearance_request(null,'submitted',null,'No');",
        role='authenticated', actor=uid('admin'), error='active Registrar')
    sql("set request.jwt.claims = '{\"amr\":[{\"method\":\"recovery\"}]}'; "
        "select public.reject_reviewed_clearance_request(null,'submitted',null,'No');",
        role='authenticated', actor=uid('registrar'), error='active Registrar')

    # Restore the original test directory after earlier reassignment tests.
    for name, role, position, department, active, password_required in users:
        sql(f"update public.profiles set position_id={quote(position)}, department_id={quote(department)}, "
            f"is_active={quote(active)},must_change_password={quote(password_required)} where id='{uid(name)}';")

    def review_verification(request_id, action='verify', remarks=None, error=None):
        return rpc('review_submitted_clearance_request',
                   dict(p_request_id=request_id, p_action=action, p_remarks=remarks),
                   role='authenticated', actor=uid('registrar'), error=error)

    def registrar_reject(request_id, status, step=None, remarks='Correct your request', error=None):
        return rpc('reject_reviewed_clearance_request',
                   dict(p_request_id=request_id, p_expected_status=status,
                        p_expected_step=step, p_remarks=remarks),
                   role='authenticated', actor=uid('registrar'), error=error)

    # Full end-to-end DATABASE flows on the final schema, using the same public
    # RPCs as Flutter. No owner privileges are used for any lifecycle action.
    for kind, category in [('graduating', None), ('alumni', None),
                           ('undergraduate', 'shiftee'), ('undergraduate', 'transferee'),
                           ('undergraduate', 'returnee')]:
        student = 'AUDIT-' + (category or kind).upper()
        extra = dict(p_undergraduate_category=category)
        if category in ('shiftee', 'transferee'):
            extra['p_reason_id'] = reasons['financial']
        if category == 'shiftee':
            extra['p_destination_program_id'] = uid('program-b')
        result = rpc('submit_clearance_request', submit(student, kind, **extra))
        request_id = result['request_id']
        reviewed = rpc('get_registrar_review_request',
                       dict(p_request_id=request_id, p_expected_status='submitted'),
                       role='authenticated', actor=uid('registrar'))
        check(reviewed['birthdate'] == '2000-01-02' and reviewed['email'] == 'student@example.invalid'
              and 'device_push_token' not in reviewed,
              f'{student}: only Registrar review receives necessary identity/contact details')
        steps = json.loads(sql(f"select json_agg(json_build_object('step',a.step_order,'office',p.code) order by a.step_order) "
                              f"from public.clearance_approvals a join public.positions p on p.id=a.position_id where a.request_id='{request_id}';"))
        check(len(steps) == (8 if kind == 'graduating' else 3 if kind == 'alumni' else 6),
              f'{student}: expected number of configurable signatories')
        complete(request_id, error='not ready')
        if kind == 'alumni':
            registrar_reject(request_id, 'submitted', remarks='', error='requires remarks')
            registrar_reject(request_id, 'submitted')
            check(resubmit(request_id, student)['status'] == 'submitted', 'Final schema: verification rejection resumes correctly')
        review_verification(request_id)
        registrar_reject(request_id, 'submitted', error='has changed')
        for entry in steps:
            step, office = entry['step'], entry['office']
            check(visible(request_id, office), f'{student}: {office} receives its turn')
            if kind == 'alumni' and step == 2:
                sign(request_id, step, 'reject', actor=office, remarks='Return documents')
                check(resubmit(request_id, student)['status'] == 'in_progress', 'Final schema: signatory rejection resumes at same step')
                check(sql(f"select status from public.clearance_approvals where request_id='{request_id}' and step_order=1;") == 'approved',
                      'Final schema: earlier approval survives resubmission')
                registrar_reject(request_id, 'in_progress', step=step + 1, error='has changed')
                registrar_reject(request_id, 'in_progress', step=step)
                check(resubmit(request_id, student)['status'] == 'in_progress', 'Registrar rejection during signatories resumes at that step')
            sign(request_id, step, 'approve', actor=office)
            sign(request_id, step, 'approve', actor=office, error='no longer pending')
        if kind == 'alumni':
            registrar_reject(request_id, 'awaiting_final_confirmation')
            check(resubmit(request_id, student)['status'] == 'awaiting_final_confirmation', 'Final schema: final rejection returns to final review')
        complete(request_id)
        complete(request_id, error='not ready')
        registrar_reject(request_id, 'awaiting_final_confirmation', error='has changed')
        saved = history(student)['requests'][0]
        check(saved['status'] == 'completed' and saved['reference_code'] == result['reference_code'] and saved['completed_at'],
              f'{student}: completed reference/date/history remain available')
        check(all(step['status'] == 'approved' and step['acted_at'] for step in saved['steps']),
              f'{student}: every saved step has an approval timestamp')
        check(sql(f"select count(*) from public.clearance_approvals where request_id='{request_id}' and became_actionable_at is null;") == '0',
              f'{student}: every step has an activation timestamp')
        check(not resubmit(request_id, student)['accepted'], f'{student}: completion cannot be reopened')
    check(rpc('submit_clearance_request', submit('AUDIT-EXEMPT', 'regular_fhe'))['status'] == 'not_required',
          'Final schema: regular FHE-covered student remains exempt')
    # Signatories can read only their OWN historical decisions through this RPC.
    # Request/table RLS stays restricted to their current actionable queue.
    migration = root / 'supabase/migrations/202611090013_signatory_history.sql'
    sql(migration.read_text(encoding='utf-8'))
    sql(migration.read_text(encoding='utf-8'))
    check(True, 'Signatory history migration applies and can be rerun')

    def signatory_history(actor='accountant', **params):
        return rpc('get_signatory_history', params, role='authenticated', actor=uid(actor))

    rpc('get_signatory_history', {}, role='anon', error='permission denied')
    for actor in ('admin', 'registrar', 'disabled', 'password-required', 'unprovisioned'):
        rpc('get_signatory_history', {}, role='authenticated', actor=uid(actor), error='active signatory')
    for method in ('recovery', 'invite'):
        claims = "SET request.jwt.claims = " + quote(json.dumps({'amr': [{'method': method}]})) + ';'
        sql(claims + 'select public.get_signatory_history();', role='authenticated',
            actor=uid('accountant'), error='active signatory')
    rpc('get_signatory_history', dict(p_page=-1), role='authenticated', actor=uid('accountant'), error='valid history page')
    rpc('get_signatory_history', dict(p_page=None), role='authenticated', actor=uid('accountant'), error='valid history page')
    rpc('get_signatory_history', dict(p_action='confirmed'), role='authenticated', actor=uid('accountant'), error='filter')
    rpc('get_signatory_history', dict(p_search='x' * 201), role='authenticated', actor=uid('accountant'), error='200 characters')
    check(True, 'History rejects anonymous, wrong-role, blocked, recovery and invalid requests')

    result = signatory_history()
    expected = int(sql(f"select count(*) from public.audit_log where actor_id='{uid('accountant')}' "
                       "and actor_role='staff' and action in ('approved','rejected') and step_order is not null;"))
    expected_today = int(sql(f"select count(*) from public.audit_log where actor_id='{uid('accountant')}' "
                             "and actor_role='staff' and action in ('approved','rejected') and step_order is not null "
                             "and occurred_at >= (date_trunc('day', now() at time zone 'Asia/Manila') at time zone 'Asia/Manila') "
                             "and occurred_at < (date_trunc('day', now() at time zone 'Asia/Manila') at time zone 'Asia/Manila') + interval '1 day';"))
    check(result['total_count'] == expected and result['done_today'] == expected_today,
          'History total and Manila daily count match immutable own audit decisions')
    entries = list(result['items'])
    for page in range(1, (expected + 24) // 25):
        entries.extend(signatory_history(p_page=page)['items'])
    expected_ids = set(json.loads(sql(f"select coalesce(json_agg(id), '[]'::json) from public.audit_log "
                                     f"where actor_id='{uid('accountant')}' and actor_role='staff' "
                                     "and action in ('approved','rejected') and step_order is not null;")))
    check(len(entries) == expected and {row['id'] for row in entries} == expected_ids,
          'Paginated history includes own saved decisions after request completion and reassignment')
    check(all(not ({'birthdate', 'email', 'device_push_token', 'actor_id'} & row.keys()) for row in entries),
          'History never returns lookup credentials, contact details, tokens or staff identities')
    check(all(row['action'] == 'approved' for row in signatory_history(p_action='approved')['items']),
          'History approval filter is applied on the server')
    check(signatory_history(p_search='no-matching-student-xxxxx')['total_count'] == 0
          and signatory_history(p_search='no-matching-student-xxxxx')['done_today'] == expected_today,
          'Search filters history without filtering the daily total')
    check(signatory_history(p_search="'%_")['total_count'] == 0,
          'Search treats SQL punctuation and wildcard characters as literal text')
    if entries:
        scoped = signatory_history(p_search=entries[0]['reference_code'])
        check(all(row['request_id'] == entries[0]['request_id'] for row in scoped['items']),
              'Reference search returns only the matching request history')
    completed_request = sql(f"select request_id from public.audit_log where actor_id='{uid('accountant')}' "
                            "and action='approved' and request_id in (select id from public.clearance_requests where status='completed') limit 1;")
    check(completed_request and not visible(completed_request, 'accountant'),
          'Own history does not broaden direct access to completed requests')

    # Windows PostgreSQL does not ship pg_cron. Stub ONLY its schedule registry,
    # not any application function, RLS policy, trigger, or publication DDL.
    in_app_migration = (root / 'supabase/migrations/202611110014_in_app_notifications.sql').read_text(encoding='utf-8')
    has_cron = sql("select exists(select 1 from pg_available_extensions where name='pg_cron');") == 't'
    if not has_cron:
        print('NOTE: pg_cron execution is not available here; testing schedule registration with a local stub.')
        sql('''create schema cron;
          create table cron.job(jobid bigint generated always as identity primary key,
            jobname text unique, schedule text, command text);
          create function cron.schedule(text,text,text) returns bigint language sql as $$
            insert into cron.job(jobname,schedule,command) values ($1,$2,$3)
            on conflict(jobname) do update set schedule=excluded.schedule,command=excluded.command
            returning jobid;
          $$;''')
        in_app_migration = in_app_migration.replace('create extension if not exists pg_cron;', '')
    sql(in_app_migration)
    sql(in_app_migration)
    check(sql("select count(*) from cron.job where jobname in ('clearance-daily-reminders','clearance-in-app-cleanup');") == '2',
          'In-app migration reruns without duplicate reminder/cleanup jobs')
    check(sql("select count(*) from pg_publication_tables where pubname='supabase_realtime' and tablename='in_app_notifications';") == '1',
          'In-app table is registered once in the Realtime publication')
    check(sql("select rowsecurity from pg_tables where schemaname='public' and tablename='in_app_notifications';") == 't',
          'In-app notification RLS is enabled')

    bell = 'public.in_app_notifications'
    def inbox(actor, request_id=None, kind=None):
        filters = [f"recipient_profile_id='{uid(actor)}'"]
        if request_id:
            filters.append(f"request_id='{request_id}'")
        if kind:
            filters.append(f"type={quote(kind)}")
        return json.loads(sql(f"select coalesce(json_agg(n), '[]') from {bell} n where " + ' and '.join(filters) + ';'))

    # Restore all holders, and add two device tokens to prove bell deduplication
    # is independent of channel/device count.
    for name, role, position, department, active, password_required in users:
        sql(f"update public.profiles set position_id={quote(position)}, department_id={quote(department)}, "
            f"is_active={quote(active)},must_change_password={quote(password_required)} where id='{uid(name)}';")
    for device in ('bell-device-1', 'bell-device-2'):
        session = uid(device)
        sql(f"insert into auth.sessions(id,user_id) values ('{session}','{uid('accountant')}');")
        register_device(device, session=session)
    request_id = rpc('submit_clearance_request', submit('BELL-TEST'))['request_id']
    check(len(inbox('registrar', request_id, 'new_request')) == 1 and not inbox('accountant', request_id),
          'Submission notifies Registrar only, before verification')
    registrar_reject(request_id, 'submitted', remarks='Private rejection text')
    resubmit(request_id, 'BELL-TEST')
    check(len(inbox('registrar', request_id, 'request_resubmitted')) == 1,
          'Verification resubmission notifies Registrar')
    review_verification(request_id)
    step_notice = inbox('accountant', request_id, 'step_reached')[0]
    check(len(inbox('accountant', request_id)) == 1 and not inbox('alumni_coordinator', request_id),
          'Verification notifies only the current position, once across multiple devices')
    delivery_key = step_notice['event_key'] + ':' + uid('accountant')
    check(sql(f"select count(*) from public.notification_log where deduplication_key like '{delivery_key}:%';") == '3',
          'Same workflow event queues email and both registered push devices')
    sql(f"select clearance_private.notify_staff_in_app({quote(step_notice['event_key'])},'step_reached','{uid('accountant')}','{request_id}');")
    check(len(inbox('accountant', request_id)) == 1,
          'Repeated event cannot create duplicate bell items')
    check(sql(f"select count(*) from public.notification_log where deduplication_key like '{delivery_key}:%';") == '3',
          'Repeated event cannot duplicate push/email outbox entries')
    sign(request_id, 1, 'approve')
    check(len(inbox('alumni_coordinator', request_id, 'step_reached')) == 1,
          'Intermediate approval alerts the next position')
    sign(request_id, 2, 'reject', actor='alumni_coordinator', remarks='Private rejection text')
    resubmit(request_id, 'BELL-TEST')
    check(len(inbox('registrar', request_id, 'request_resubmitted')) == 2
          and len(inbox('alumni_coordinator', request_id, 'step_reached')) == 2,
          'Signatory resubmission alerts Registrar and the reopened step')
    sign(request_id, 2, 'approve', actor='alumni_coordinator')
    check(len(inbox('department_head', request_id, 'step_reached')) == 1 and not inbox('wrong-head', request_id),
          'Step notification respects department-scoped assignment')
    sign(request_id, 3, 'approve', actor='department_head')
    check(len(inbox('registrar', request_id, 'ready_for_confirmation')) == 1,
          'Last signatory approval alerts Registrar for final confirmation')
    registrar_reject(request_id, 'awaiting_final_confirmation')
    resubmit(request_id, 'BELL-TEST')
    check(len(inbox('registrar', request_id, 'request_resubmitted')) == 3,
          'Final resubmission alerts Registrar without restarting signatories')
    complete(request_id)

    # Access as real database API roles, not the owner who bypasses RLS.
    sql(f'select * from {bell};', role='anon', error='permission denied')
    for actor in ('accountant', 'registrar', 'admin', 'unprovisioned'):
        check(sql(f"select count(*) from {bell} where recipient_profile_id <> '{uid(actor)}';",
                  role='authenticated', actor=uid(actor)) == '0', f'{actor} cannot read other inboxes')
        sql(f"insert into {bell} default values;", role='authenticated', actor=uid(actor), error='permission denied')
        sql(f"delete from {bell};", role='authenticated', actor=uid(actor), error='permission denied')
        sql("select clearance_private.notify_staff_in_app('forged','new_request',null,null);",
            role='authenticated', actor=uid(actor), error='permission denied')
        sql('select clearance_private.cleanup_in_app_notifications();', role='authenticated', actor=uid(actor), error='permission denied')
    notice_id = step_notice['id']
    sql(f"update {bell} set read_at=now() where id='{notice_id}';", role='authenticated', actor=uid('registrar'))
    check(sql(f"select read_at is null from {bell} where id='{notice_id}';") == 't',
          'Cross-user mark-read changes zero rows')
    sql(f"update {bell} set read_at='2099-01-01' where id='{notice_id}';", role='authenticated', actor=uid('accountant'))
    first_read = sql(f"select read_at from {bell} where id='{notice_id}';")
    check(sql(f"select read_at <= clock_timestamp() from {bell} where id='{notice_id}';") == 't',
          'Own mark-read uses server time instead of a forged timestamp')
    sql(f"update {bell} set read_at=now() where id='{notice_id}';", role='authenticated', actor=uid('accountant'))
    check(sql(f"select read_at from {bell} where id='{notice_id}';") == first_read, 'First read timestamp is stable on repeated updates')
    sql(f"update {bell} set read_at=null where id='{notice_id}';", role='authenticated', actor=uid('accountant'), error='only be marked read')
    for column, value in [('title', "'Changed'"), ('body', "'Changed'"), ('recipient_profile_id', quote(uid('admin'))),
                          ('request_id', 'null'), ('created_at', 'now()'), ('event_key', "'forged'")]:
        sql(f"update {bell} set {column}={value} where id='{notice_id}';", role='authenticated', actor=uid('accountant'), error='permission denied')
    for flag in ('is_active=false', 'must_change_password=true'):
        sql(f"update public.profiles set {flag} where id='{uid('accountant')}';")
        check(sql(f'select count(*) from {bell};', role='authenticated', actor=uid('accountant')) == '0',
              f'Inbox is inaccessible when {flag}')
        sql(f"update public.profiles set is_active=true,must_change_password=false where id='{uid('accountant')}';")
    for method in ('recovery', 'invite'):
        claims = 'set request.jwt.claims = ' + quote(json.dumps({'amr': [{'method': method}]})) + ';'
        check(sql(claims + f'select count(*) from {bell};', role='authenticated', actor=uid('accountant')) == '0',
              f'{method} session cannot read inbox')
    sql(f'update {bell} set read_at=now() where read_at is null;', role='authenticated', actor=uid('registrar'))
    check(sql(f"select count(*) from {bell} where read_at is null;", role='authenticated', actor=uid('registrar')) == '0',
          'Mark all read updates only the current user inbox')

    overdue_request = rpc('submit_clearance_request', submit('BELL-OVERDUE'))['request_id']
    review_verification(overdue_request)
    # Earlier timestamp tests deliberately leave old pending requests behind.
    # Reset only test fixtures so this check isolates the overdue boundary.
    sql("update public.clearance_approvals set became_actionable_at=now() where status='pending';")
    sql('select clearance_private.queue_daily_reminders();')
    check(not inbox('accountant', kind='overdue_reminder'), 'Fresh pending work does not produce overdue bell items')
    sql(f"update public.clearance_approvals set became_actionable_at=now()-interval '121 hours' "
        f"where request_id='{overdue_request}' and step_order=1;")
    sql('select clearance_private.queue_daily_reminders(); select clearance_private.queue_daily_reminders();')
    check(len(inbox('accountant', kind='overdue_reminder')) == 1,
          'Five-day overdue reminder is created once per recipient/Manila day')
    check(not inbox('wrong-head', kind='overdue_reminder') and not inbox('registrar', kind='overdue_reminder'),
          'Overdue reminders target only eligible signatories')
    check(sql(f"select count(*) from {bell} where title || body ~ '2000-01-02|example.invalid|Private rejection|Test Student|BELL-TEST';") == '0',
          'Notification text contains no birthdates, names, emails, IDs, or rejection remarks')

    old_id = uid('expired-bell')
    sql(f"insert into {bell}(id,recipient_profile_id,type,title,body,event_key,created_at) "
        f"values ('{old_id}','{uid('registrar')}','new_request','Old','Old','old-test',now()-interval '91 days');")
    retained = sql(f"select count(*) from {bell} where id <> '{old_id}';")
    sql('select clearance_private.cleanup_in_app_notifications();')
    check(sql(f"select count(*) from {bell} where id='{old_id}';") == '0' and sql(f'select count(*) from {bell};') == retained,
          'Cleanup deletes only notifications older than 90 days')

    sql("select cron.schedule('clearance-daily-reminders', '30 1 * * *', 'select clearance_private.queue_daily_reminders();');")
    sql(in_app_migration)
    check(sql(f'select count(*) from {bell};') == retained,
          'Migration rerun preserves existing inbox rows and does not backfill duplicates')
    check(sql("select schedule from cron.job where jobname='clearance-daily-reminders';") == '30 1 * * *',
          'Migration preserves a customized existing reminder schedule')

    detail_migration = (root / 'supabase/migrations/202611120015_request_detail_actions.sql').read_text(encoding='utf-8')
    sql(detail_migration)
    sql(detail_migration)
    check(True, 'Request action/detail migration applies and can be rerun')

    def detail(request_id, actor='registrar', role='authenticated', error=None):
        return rpc('get_executive_request_detail', dict(p_request_id=request_id),
                   actor=uid(actor), role=role, error=error)

    def audit_count(request_id):
        return sql(f"select count(*) from public.audit_log where request_id='{request_id}';")

    def reject_invalid_actions(request_id, stage):
        before = audit_count(request_id)
        if stage != 'submitted':
            review_verification(request_id, error='no longer awaiting verification')
        if stage != 'awaiting_final_confirmation':
            complete(request_id, error='not ready')
        if stage not in ('submitted', 'awaiting_final_confirmation'):
            registrar_reject(request_id, stage, step=1, error='only requests awaiting')
        sign(request_id, 999, 'approve', error='no longer pending')
        sign(request_id, 999, 'reject', remarks='Wrong turn', error='no longer pending')
        for actor in ('admin', 'accountant', 'disabled', 'password-required', 'unprovisioned'):
            rpc('review_submitted_clearance_request', dict(p_request_id=request_id, p_action='verify'),
                role='authenticated', actor=uid(actor), error='active Registrar')
            rpc('reject_reviewed_clearance_request', dict(p_request_id=request_id, p_expected_status='submitted',
                p_expected_step=None, p_remarks='Wrong role'), role='authenticated', actor=uid(actor), error='active Registrar')
            complete(request_id, actor=actor, error='active Registrar')
        for actor in ('admin', 'registrar', 'disabled', 'password-required', 'unprovisioned'):
            sign(request_id, 1, 'approve', actor=actor, error='active signatory')
            sign(request_id, 1, 'reject', actor=actor, remarks='Wrong role', error='active signatory')
        check(audit_count(request_id) == before, f'{stage}: invalid transitions/roles produce no audit entries')

    current = rpc('submit_clearance_request', submit('DETAIL-ACTIONS'))['request_id']
    reject_invalid_actions(current, 'submitted')
    for actor in ('registrar', 'admin'):
        d = detail(current, actor=actor)
        check(d['birthdate'] == '2000-01-02' and d['email'] == 'student@example.invalid'
              and len(d['clearance_approvals']) == 3 and d['status'] == 'submitted',
              f'{actor} receives complete private details and ordered timeline')
        check('device_push_token' not in d and 'actor_id' not in json.dumps(d), 'Details omit device tokens and staff identities')
    for actor in ('accountant', 'disabled', 'password-required', 'unprovisioned'):
        detail(current, actor=actor, error='active Admin or Registrar')
    detail(current, role='anon', error='permission denied')
    sql(recovery_claim + f"select public.get_executive_request_detail('{current}');",
        role='authenticated', actor=uid('registrar'), error='active Admin or Registrar')
    for actor in ('admin', 'registrar', 'accountant'):
        for table in ('clearance_requests', 'clearance_approvals', 'audit_log'):
            sql(f'update public.{table} set id=id;', role='authenticated', actor=uid(actor), error='permission denied')
            sql(f'delete from public.{table};', role='authenticated', actor=uid(actor), error='permission denied')
    before = audit_count(current)
    registrar_reject(current, 'submitted', remarks='   ', error='requires remarks')
    check(audit_count(current) == before, 'Blank rejection has no audit side effect')
    registrar_reject(current, 'submitted', remarks='Correct enrollment')
    reject_invalid_actions(current, 'rejected')
    d = detail(current)
    check(d['rejecting_office'] == 'Registrar' and d['rejection_remarks'] == 'Correct enrollment'
          and d['rejected_at'] is not None, 'Verification rejection displays office, remarks and audit date')
    resubmit(current, 'DETAIL-ACTIONS')
    review_verification(current)
    reject_invalid_actions(current, 'in_progress')
    # Even the internal workflow rejects Registrar intervention during signatories.
    before = audit_count(current)
    sql(f"set request.jwt.claim.sub='{uid('registrar')}'; select public.act_on_clearance_request('{current}','reject','No');",
        error='only requests awaiting')
    check(audit_count(current) == before and detail(current)['status'] == 'in_progress',
          'Internal engine also enforces Registrar rejection restriction without mutation')
    sign(current, 1, 'reject', remarks='Return documents')
    d = detail(current)
    check(d['rejecting_office'] == d['clearance_approvals'][0]['position_name']
          and d['rejection_remarks'] == 'Return documents' and d['rejected_at'] is not None,
          'Signatory rejection displays the rejecting office, remarks and date')
    resubmit(current, 'DETAIL-ACTIONS')
    for step, actor in [(1, 'accountant'), (2, 'alumni_coordinator'), (3, 'department_head')]:
        if step == 3:
            sign(current, step, 'approve', actor='wrong-head', error='no longer pending')
        before = audit_count(current)
        sign(current, step, 'approve', actor=actor)
        check(int(audit_count(current)) == int(before) + 1, 'Successful approval records exactly one audit entry')
        sign(current, step, 'approve', actor=actor, error='no longer pending')
    reject_invalid_actions(current, 'awaiting_final_confirmation')
    registrar_reject(current, 'awaiting_final_confirmation', remarks='Final correction')
    d = detail(current)
    check(d['rejecting_office'] == 'Registrar' and d['rejected_at'] is not None,
          'Final rejection identifies Registrar and date')
    resubmit(current, 'DETAIL-ACTIONS')
    before = audit_count(current)
    complete(current)
    check(int(audit_count(current)) == int(before) + 1, 'Completion records exactly one audit entry')
    reject_invalid_actions(current, 'completed')
    check(detail(current)['completed_at'] is not None, 'Read-only completed detail includes completion timestamp')

    # Minimal Storage schema stub: verifies PostgreSQL grants/RLS/RPCs only.
    # Actual uploads, MIME/size enforcement and signed URLs need the Storage API.
    sql('''
      create schema storage;
      create table storage.buckets (
        id text primary key, name text not null, public boolean not null,
        file_size_limit bigint, allowed_mime_types text[]
      );
      create table storage.objects (
        id uuid primary key default gen_random_uuid(), bucket_id text references storage.buckets(id),
        name text not null, unique(bucket_id, name)
      );
      alter table storage.objects enable row level security;
      create function storage.foldername(name text) returns text[] language sql immutable as $$
        select (string_to_array(name, '/'))[1:array_length(string_to_array(name, '/'), 1)-1];
      $$;
      grant usage on schema storage to anon, authenticated;
      grant select, insert, update, delete on storage.objects to anon, authenticated;
      grant execute on function storage.foldername(text) to authenticated;
    ''')
    photo_migration = root / 'supabase/migrations/202611120016_profile_photos.sql'
    sql(photo_migration.read_text(encoding='utf-8'))
    check(sql("select public::text || ':' || file_size_limit from storage.buckets where id='staff-photos';") == 'false:307199',
          'Photo bucket is private and capped below 300KB')
    sql(f"update public.profiles set is_active=true, must_change_password=false where id in ('{uid('saso')}','{uid('librarian')}','{uid('admin')}','{uid('registrar')}');")
    check(sql(f"select prompted_for_photo from public.profiles where id='{uid('admin')}';") == 't',
          'Existing accounts that finished setup do not receive onboarding again')
    sql(f"update public.profiles set prompted_for_photo=false where id='{uid('saso')}';")
    rpc('claim_profile_photo_prompt', {}, error='permission denied')
    rpc('claim_profile_photo_prompt', {}, role='authenticated', actor=uid('password-required'), error='active staff')
    with ThreadPoolExecutor(max_workers=2) as executor:
        claims = list(executor.map(lambda _: sql('select public.claim_profile_photo_prompt();', role='authenticated', actor=uid('saso')) == 't', range(2)))
    check(sum(claims) == 1, 'Only one device can claim the one-time photo prompt')
    check(sql('select public.claim_profile_photo_prompt();', role='authenticated', actor=uid('saso')) == 'f',
          'Prompt remains consumed after Skip, dismissal or another login')
    for column, value in [('prompted_for_photo', 'false'), ('photo_path', "'anything'")]:
        sql(f"update public.profiles set {column}={value} where id='{uid('saso')}';", role='authenticated', actor=uid('saso'), error='permission denied')
    photo = f"{uid('saso')}/1.jpg"
    insert_photo = f"insert into storage.objects(bucket_id,name) values ('staff-photos','{photo}');"
    sql(insert_photo, role='authenticated', actor=uid('librarian'), error='row-level security')
    sql(insert_photo, role='authenticated', actor=uid('admin'), error='row-level security')
    sql(insert_photo, role='authenticated', actor=uid('saso'))
    rpc('set_own_profile_photo', {'p_path': photo}, role='authenticated', actor=uid('librarian'), error='own profile photo')
    rpc('set_own_profile_photo', {'p_path': f"{uid('saso')}/999.jpg"}, role='authenticated', actor=uid('saso'), error='own profile photo')
    sql(f"select public.set_own_profile_photo('{photo}');", role='authenticated', actor=uid('saso'))
    check(sql(f"select photo_path from public.profiles where id='{uid('saso')}';") == photo,
          'User can publish only an uploaded photo from their own folder')
    for actor, total in [('saso', '1'), ('librarian', '0'), ('admin', '1'), ('registrar', '1')]:
        check(sql('select count(*) from storage.objects;', role='authenticated', actor=uid(actor)) == total,
              f'Private staff photo visibility for {actor}')
    check(sql('select count(*) from storage.objects;', role='anon') == '0', 'Anonymous students cannot access staff photos')
    sql(f"delete from storage.objects where name='{photo}';", role='authenticated', actor=uid('librarian'))
    check(sql('select count(*) from storage.objects;') == '1', 'Other staff cannot delete a photo')
    sql(f"update storage.objects set name='{uid('librarian')}/2.jpg' where name='{photo}';", role='authenticated', actor=uid('admin'))
    check(sql(f"select count(*) from storage.objects where name='{photo}';") == '1', 'Even Admin cannot replace another staff photo')
    rpc('clear_profile_photo', {'p_profile_id': uid('saso'), 'p_path': photo}, role='authenticated', actor=uid('registrar'), error='only your own')
    sql(f"delete from storage.objects where name='{photo}';", role='authenticated', actor=uid('admin'))
    sql(f"select public.clear_profile_photo('{uid('saso')}','{photo}');", role='authenticated', actor=uid('admin'))
    check(sql(f"select photo_path is null and prompted_for_photo from public.profiles where id='{uid('saso')}';") == 't',
          'Admin can remove photos without resetting the onboarding prompt')

    email_migration = (root / 'supabase/migrations/202611130017_student_email_updates.sql').read_text(encoding='utf-8')
    sql(email_migration)
    email_request = rpc('submit_clearance_request', submit('EMAIL-ONLY'))['request_id']
    def student_mail():
        return json.loads(sql(f"select json_agg(student_email order by created_at,id) from public.notification_log where request_id='{email_request}' and profile_id is null and channel='email';"))
    check(len(student_mail()) == 1 and student_mail()[0]['action'] == 'submitted', 'Submission queues one confirmation email')
    check(sql(f"select count(*) from public.notification_log where request_id='{email_request}' and channel='push' and profile_id is null;") == '0', 'Submission adds no student push')
    # Exercise the audit-trigger contract independently of role reassignment fixtures.
    sql(f"insert into public.audit_log(request_id,action,actor_role,actor_id) values ('{email_request}','verified','registrar','{uid('registrar')}');")
    steps = json.loads(sql(f"select json_agg(a order by step_order) from public.clearance_approvals a where request_id='{email_request}';"))
    for step in steps:
        sql(f"insert into public.audit_log(request_id,action,step_order,actor_role,actor_id) values ('{email_request}','approved',{step['step_order']},'staff','{uid('accountant')}');")
    for action in ['rejected','resubmitted','confirmed']:
        sql(f"insert into public.audit_log(request_id,action,remarks,actor_role) values ('{email_request}','{action}','PRIVATE REMARKS','student');")
    emails = student_mail()
    approvals = sorted([e for e in emails if e['action'] == 'approved'], key=lambda e: e['step'])
    check([e['step'] for e in approvals] == list(range(1,len(steps)+1)), 'Approval emails use ordinal progress from configured steps')
    check(approvals[-1]['next_role'] is None and approvals[-1]['total'] == len(steps), 'Last approval includes final-confirmation milestone')
    check(all(e['role'] == step['position_name'] for e,step in zip(approvals,steps)), 'Email uses position roles, never staff names')
    check(len(emails) == len(steps)+5, 'Exactly one student email per lifecycle event including final approval')
    check('PRIVATE REMARKS' not in json.dumps(emails) and 'student@example.invalid' not in json.dumps(emails) and '2000-01-02' not in json.dumps(emails), 'Snapshots exclude private student and audit fields')
    replay = sql(f"select id from public.audit_log where request_id='{email_request}' and action='approved' limit 1;")
    sql(f"select clearance_private.queue_notification('audit:{replay}', 'request_status', 'Replay', 'Replay', null, '{email_request}');")
    check(student_mail() == emails, 'Requeuing the same audit event creates no duplicate email')
    check(sql(f"select count(*) from public.notification_log where request_id='{email_request}' and profile_id is null and channel='push';") == str(len(emails)-1), 'Existing non-submission events still each queue one push')
    sql(email_migration)
    check(student_mail() == emails, 'Migration rerun preserves event snapshots and deduplication')
    sql('select student_email from public.notification_log;', role='anon', error='permission denied')

    from deficiency_checks import run as run_deficiency_checks
    run_deficiency_checks(globals())

    from student_identity_checks import run as run_identity_checks
    run_identity_checks(globals())
    from document_choices_checks import run as run_document_checks
    run_document_checks(globals())
    from attachment_checks import run as run_attachment_checks
    run_attachment_checks(globals())
    from comment_hold_checks import run as run_comment_hold_checks
    run_comment_hold_checks(globals())
    from approval_security_checks import run as run_approval_security_checks
    run_approval_security_checks(globals())
    from claiming_checks import run as run_claiming_checks
    run_claiming_checks(globals())
    from delegation_checks import run as run_delegation_checks
    run_delegation_checks(globals())
    sql((root/'supabase/migrations/202612250028_setup_audit.sql').read_text())
    rpc('save_setup_settings',dict(p_values='{"approval_pin_required":false,"web_inactivity_minutes":15}'),role='authenticated',actor=uid('admin'))
    check(sql("select count(*) from public.setup_audit_log where table_name='app_settings' and actor_id is not null;")=='2','Setup setting changes are audited atomically')
    rpc('save_setup_settings',dict(p_values='{"approval_pin_required":true}'),role='authenticated',actor=uid('registrar'),error='Admin required')
    rpc('save_setup_settings',dict(p_values='{"allowed_student_email_domains":["bad domain"]}'),role='authenticated',actor=uid('admin'),error='valid lowercase')
    sql("insert into public.setup_audit_log(table_name,operation) values('fake','fake');",role='authenticated',actor=uid('admin'),error='permission denied')
    check(sql('select count(*) from public.setup_audit_log;',role='authenticated',actor=uid('registrar'))=='0','Setup audit is Admin-only')
    from hosting_checks import run as run_hosting_checks
    run_hosting_checks(globals())
    # Only this uniquely named disposable database is captured. It contains
    # synthetic fixtures, never hosted or real student data. Speeds up rerunning
    # new final-schema checks without weakening the complete migration run.
    pg_dump = shutil.which('pg_dump')
    if pg_dump:
        dump = subprocess.run([pg_dump, '-h', '127.0.0.1', '-p', str(args.port),
                               '-U', 'postgres', '-d', database, '--no-owner'],
                              capture_output=True, text=True, encoding='utf-8', check=True)
        audit_snapshot.parent.mkdir(parents=True, exist_ok=True)
        audit_snapshot.write_text(dump.stdout, encoding='utf-8')
    from system_audit_checks import run as run_system_audit_checks
    run_system_audit_checks(globals())
    from student_diagnostics_checks import run as run_diagnostics_checks
    run_diagnostics_checks(globals())
    from staff_account_checks import run as run_staff_account_checks
    run_staff_account_checks(globals())
    from release_pin_checks import run as run_release_checks
    run_release_checks(globals())
    print(f'\nAll {checks} schema checks passed.')
finally:
    sql(f'drop database {database};', db='postgres')
