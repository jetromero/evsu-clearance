"""Test the manual rotation using the existing isolated PostgreSQL test fixtures.

Run: python supabase/tests/reference_rotation_checks.py --port 55439
Never point this at a hosted project. The harness uses a throwaway database.
"""
import json
import subprocess
from pathlib import Path


def run(ctx):
    sql, check, root = (ctx[key] for key in ('sql', 'check', 'root'))
    script = (root / 'supabase/setup/rotate_existing_reference_codes.sql').read_text()
    preview = script.split('-- END PREVIEW')[0]
    committed = script.rsplit('rollback;', 1)[0] + 'commit;\n'
    report_query = script.split('-- One result row,')[1].split('-- DEFAULT:')[0]
    report_query = report_query[report_query.index('\nselect '):]

    def batch_sql(source):
        # Send the WHOLE file in one query, as an SQL editor/API does. psql stdin
        # (used by the shared harness) instead sends statements individually.
        result = subprocess.run(
            [ctx['psql'], '-X', '-qAt', '-v', 'ON_ERROR_STOP=1',
             '-h', '127.0.0.1', '-p', str(ctx['args'].port), '-U', 'postgres',
             '-d', ctx['database'], '-c', source],
            capture_output=True, text=True, encoding='utf-8',
        )
        if result.returncode:
            raise AssertionError(result.stderr)
        return result.stdout.strip()

    def rows(table):
        return json.loads(sql(
            f"select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text), '[]') "
            f'from public.{table} t;'))

    # Ensure the reported legacy example is represented, including a queued email.
    request_id = sql('select request_id from public.notification_log '
                     "where student_email is not null and status='queued' limit 1;")
    sql(f"update public.clearance_requests set reference_code='EVSU-QXNWG8FV' where id='{request_id}';")
    sql(f"update public.notification_log set student_email=jsonb_set(student_email, '{{reference}}', "
        f"'\"EVSU-QXNWG8FV\"') where request_id='{request_id}' and student_email is not null;")
    sent_id = sql("select id from public.notification_log where student_email is not null limit 1;")
    sql(f"update public.notification_log set status='sent', sent_at=now() where id='{sent_id}';")
    # Earlier worker tests deliberately leave leases behind. Simulate a paused,
    # drained sender before taking the migration's baseline snapshots.
    sql("update public.notification_log set lease_id=null, lease_until=null "
        "where status in ('queued', 'failed');")
    before = rows('clearance_requests')
    notifications_before = rows('notification_log')
    related_tables = json.loads(sql("""
      select jsonb_agg(distinct c.conrelid::regclass::text)
      from pg_constraint c where c.contype='f'
      and c.confrelid='public.clearance_requests'::regclass
      and c.conrelid <> 'public.notification_log'::regclass;
    """))
    related_before = {table: rows(table.removeprefix('public.')) for table in related_tables}

    report = sql(preview)
    check(str(len(before)) in report and 'EVSU-QXNWG8FV' not in report,
          'Read-only preview reports target count without exposing complete old codes')
    check('Run the whole migration file' in sql(report_query),
          'Report in a fresh editor connection gives instructions instead of a missing-table error')
    rehearsal_report = batch_sql(script)
    check('Checks passed' in rehearsal_report and 'EVSU-QXNWG8FV' not in rehearsal_report,
          'Whole-file query returns the masked rehearsal report')
    check('Run the whole migration file' in batch_sql(script + report_query),
          'Re-reading the report after ROLLBACK does not query a dropped temporary table')
    check(rows('clearance_requests') == before and rows('notification_log') == notifications_before,
          'Default ROLLBACK preserves every request and notification field')
    check(sql("select count(*) from information_schema.columns where table_schema='public' "
              "and table_name='clearance_requests' and column_name='legacy_reference_code';") == '0',
          'Default ROLLBACK also removes the new column')

    # Force exhaustion to prove collisions cannot leave a partially migrated DB.
    generator = sql("select pg_get_functiondef('clearance_private.generate_reference_code()'::regprocedure);")
    existing = next(row['reference_code'] for row in before if len(row['reference_code']) == 19)
    sql("create or replace function clearance_private.generate_reference_code() returns text "
        f"language plpgsql volatile set search_path='' as $$ begin return '{existing}'; end; $$;")
    try:
        sql(committed, error='after 100 attempts')
        check(rows('clearance_requests') == before, 'Collision exhaustion aborts the entire migration')
    finally:
        sql(generator)

    lease_id = sql("select id from public.notification_log where status='queued' "
                   "and channel='email' and profile_id is null limit 1;")
    sql(f"update public.notification_log set lease_until=now()+interval '5 minutes' where id='{lease_id}';")
    sql(committed, error='Notification delivery is in progress')
    sql(f"update public.notification_log set lease_until=null where id='{lease_id}';")

    lookup_definition = sql("select pg_get_functiondef('public.student_lookup_reference(text,text,text)'::regprocedure);")
    batch_sql(committed)
    after = rows('clearance_requests')
    previous = {row['id']: row for row in before}
    check(len(after) == len(before), 'Commit preserves the request count')
    for row in after:
        saved = dict(row)
        old_code = saved.pop('legacy_reference_code')
        new_code = saved['reference_code']
        saved['reference_code'] = old_code
        check(saved == previous[row['id']] and new_code != old_code,
              'Request keeps its UUID, original reference and all other fields')
    for table, snapshot in related_before.items():
        check(rows(table.removeprefix('public.')) == snapshot, f'{table}: every related record is unchanged')

    active = {row['id']: row['reference_code'] for row in after}
    expected_notifications = []
    for row in notifications_before:
        item = dict(row)
        if (item['channel'] == 'email' and item['profile_id'] is None
                and item['status'] in ('queued', 'failed') and isinstance(item['student_email'], dict)):
            item['student_email'] = dict(item['student_email'], reference=active[item['request_id']])
        expected_notifications.append(item)
    check(sorted(rows('notification_log'), key=lambda r: r['id']) ==
          sorted(expected_notifications, key=lambda r: r['id']),
          'Only unsent email reference snapshots change; sent emails and notification links stay intact')
    check(sql("select pg_get_functiondef('public.student_lookup_reference(text,text,text)'::regprocedure);") ==
          lookup_definition, 'Lookup implementation remains exactly unchanged')
    lookup = ctx['rpc']
    for code, count in [(active[request_id].lower(), 1), ('EVSU-QXNWG8FV', 0)]:
        result = lookup('student_lookup_reference', dict(p_reference=code,
                        p_ip_hash='7'*64, p_device_hash='8'*64), role='service_role')
        check(len(result['requests']) == count, 'New code works case-insensitively; old code is rejected')
    for role in ('anon', 'authenticated'):
        sql('select legacy_reference_code from public.clearance_requests;', role=role, error='permission denied')
    batch_sql(committed)
    check(rows('clearance_requests') == after, 'Committed rerun preserves new codes and original legacy values')
    check('|0|' in sql(preview), 'Preview reports zero targets after commit')


if __name__ == '__main__':
    # Reuse the full real migration/fixture sequence without editing its runner.
    runner = Path(__file__).with_name('run_schema_checks.py')
    source = runner.read_text(encoding='utf-8')
    marker = "    print(f'\\nAll {checks} schema checks passed.')"
    assert marker in source, 'Test harness completion marker changed'
    source = source.replace(marker,
                            '    from reference_rotation_checks import run as run_rotation_checks\n'
                            '    run_rotation_checks(globals())\n' + marker)
    exec(compile(source, str(runner), 'exec'), {'__file__': str(runner), '__name__': '__main__'})
