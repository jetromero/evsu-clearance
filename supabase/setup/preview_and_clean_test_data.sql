-- Manual SQL Editor script. Run as the project database administrator.
-- Choose the postgres database role in SQL Editor and end any user impersonation.
-- To check the current connection, run this SELECT alone:
-- select current_user, pg_catalog.row_security_active('public.profiles') as profiles_rls_applies;
-- If true, ask the project database administrator to run the preview. Keep RLS enabled.
-- A: Highlight from the very top through END A and run. Save the report.
-- B: Copy the preview's review code into B. For a rehearsal, highlight from the very top through END B and run.
--    Re-running A with B works even if the editor gives you a new connection.
-- C: Highlight just C to verify after a rehearsal or a permanent cleanup.
--
-- A. Preview. The setup defines session-local queries only. The report itself
-- runs in a read-only transaction, with one consistent view of the database.
begin;
do $$
begin
  if pg_catalog.row_security_active('public.profiles') then
    raise exception 'SQL Editor role "%" is subject to RLS on profiles. The preview needs a complete staff list.', current_user
      using errcode = '42501', hint = 'Select the project database administrator role in SQL Editor and rerun Part A from the top.';
  end if;
end $$;
create or replace temp view evsu_cleanup_codes(code) as values
  ('EVSU-H8FJ5CFY'), ('EVSU-BF3610AE'), ('EVSU-FF3VQ6B3'),
  ('EVSU-6AHHGQHT'), ('EVSU-8UJ7LWMR');
create or replace temp view evsu_cleanup_emails(email) as values
  ('jetvensonromero@gmail.com'), ('jetvenson.romero@evsu.edu.ph');

create or replace temp view evsu_cleanup_requests as
select r.id, c.code from pg_temp.evsu_cleanup_codes c
join public.clearance_requests r on r.reference_code = c.code;

create or replace temp view evsu_cleanup_staff as
select p.id, e.email, p.role, p.is_active, p.photo_path
from pg_temp.evsu_cleanup_emails e
join public.profiles p on lower(p.email) = e.email
join auth.users u on u.id = p.id and lower(u.email) = e.email;

create or replace function pg_temp.evsu_check_lists() returns void
language plpgsql stable as $$
declare item record;
begin
  if pg_catalog.row_security_active('public.profiles') then
    raise exception 'Role "%" is subject to profiles RLS in this transaction. Staff counts cannot be verified.', current_user
      using errcode = '42501', hint = 'Run the whole selection using the project database administrator connection.';
  end if;
  for item in select c.code, count(r.id) as n from pg_temp.evsu_cleanup_codes c
    left join public.clearance_requests r on r.reference_code = c.code group by c.code
  loop
    if item.n <> 1 then
      raise exception '% matches % clearance requests. Expected exactly one.', item.code, item.n;
    end if;
  end loop;
  for item in select e.email,
    (select count(*) from auth.users u where lower(u.email) = e.email) as users,
    (select count(*) from public.profiles p where lower(p.email) = e.email) as profiles,
    (select count(*) from pg_temp.evsu_cleanup_staff s where s.email = e.email) as paired
    from pg_temp.evsu_cleanup_emails e
  loop
    if (item.users, item.profiles, item.paired) <> (1, 1, 1) then
      raise exception '% matches % Auth users, % profiles and % same-ID pairs. Expected one of each.',
        item.email, item.users, item.profiles, item.paired;
    end if;
  end loop;
end $$;

-- One row per app record. Capture both labels when a row belongs to a listed
-- staff member AND a request. The token key stays internal to the transaction.
create or replace temp view evsu_cleanup_app(tbl, row_key, reference_code, staff_email) as
select 'clearance_requests', id::text, code, null::text from pg_temp.evsu_cleanup_requests
union all
select 'clearance_approvals', a.id::text, r.code, null from public.clearance_approvals a
join pg_temp.evsu_cleanup_requests r on r.id = a.request_id
union all
select 'exit_survey_responses', x.request_id::text, r.code, null from public.exit_survey_responses x
join pg_temp.evsu_cleanup_requests r on r.id = x.request_id
union all
select 'audit_log', a.id::text, q.reference_code, s.email from public.audit_log a
join public.clearance_requests q on q.id = a.request_id
left join pg_temp.evsu_cleanup_requests r on r.id = a.request_id
left join pg_temp.evsu_cleanup_staff s on s.id = a.actor_id
where r.id is not null or s.id is not null
union all
select 'in_app_notifications', n.id::text, q.reference_code, s.email from public.in_app_notifications n
left join public.clearance_requests q on q.id = n.request_id
left join pg_temp.evsu_cleanup_requests r on r.id = n.request_id
left join pg_temp.evsu_cleanup_staff s on s.id = n.recipient_profile_id
where r.id is not null or s.id is not null
union all
select 'notification_log', n.id::text, coalesce(q.reference_code, event.reference_code), s.email
from public.notification_log n
left join public.clearance_requests q on q.id = n.request_id
left join pg_temp.evsu_cleanup_requests r on r.id = n.request_id
left join pg_temp.evsu_cleanup_staff s on s.id = n.profile_id
-- Migration 010 stores only profile_id on staff push copies. Migration 014
-- supplies this exact key, even if its 90-day bell item has already expired.
left join (
  select a.id, q.reference_code, r.id as targeted from public.audit_log a
  join public.clearance_requests q on q.id = a.request_id
  left join pg_temp.evsu_cleanup_requests r on r.id = a.request_id
) event on n.request_id is null and n.channel = 'push' and n.notification_type = 'request_status'
  and event.id::text = split_part(n.deduplication_key, ':', 2)
  and n.deduplication_key = 'staff-audit:' || event.id || ':' || n.profile_id || ':push:' || md5(n.recipient)
where r.id is not null or s.id is not null or event.targeted is not null
union all
select 'staff_push_tokens', t.token, null, s.email from public.staff_push_tokens t
join pg_temp.evsu_cleanup_staff s on s.id = t.profile_id
union all
select 'profiles', id::text, null, email from pg_temp.evsu_cleanup_staff;

-- Storage can contain old photo versions even when profiles.photo_path is null.
-- Inspect both ownership columns for older Storage installations. Only standard
-- app JPEG paths with no conflicting owner qualify for manual photo removal.
create or replace temp view evsu_cleanup_storage as
select s.email, o.bucket_id, o.name,
  o.bucket_id = 'staff-photos' and o.name ~ ('^' || s.id || '/[0-9]+[.]jpg$')
    and coalesce(to_jsonb(o)->>'owner_id', s.id::text) = s.id::text
    and coalesce(to_jsonb(o)->>'owner', s.id::text) = s.id::text as is_avatar
from storage.objects o join pg_temp.evsu_cleanup_staff s on
  (o.bucket_id = 'staff-photos' and split_part(o.name, '/', 1) = s.id::text)
  or s.id::text in (to_jsonb(o)->>'owner_id', to_jsonb(o)->>'owner');

create or replace temp view evsu_cleanup_blockers(reason, detail) as
select 'Last Admin or Registrar', s.role from pg_temp.evsu_cleanup_staff s
where s.role in ('admin', 'registrar') and not exists (
  select 1 from public.profiles p join auth.users u on u.id = p.id
  where p.role = s.role and p.is_active and u.deleted_at is null
    and (u.banned_until is null or u.banned_until <= now())
    and not exists (select 1 from pg_temp.evsu_cleanup_staff gone where gone.id = p.id))
group by s.role
union all
select 'Staff recorded on a retained request', r.reference_code || ' / ' || s.email
from public.clearance_requests r join pg_temp.evsu_cleanup_staff s
on s.id in (r.registrar_verified_by, r.completed_by)
where not exists (select 1 from pg_temp.evsu_cleanup_requests gone where gone.id = r.id)
union all
select distinct 'Staff recorded on a retained approval', r.reference_code || ' / ' || s.email
from public.clearance_approvals a join public.clearance_requests r on r.id = a.request_id
join pg_temp.evsu_cleanup_staff s on s.id = a.acted_by
where not exists (select 1 from pg_temp.evsu_cleanup_requests gone where gone.id = r.id)
union all
select 'Storage object needs separate review', email || ' / ' || bucket_id || '/' || name
from pg_temp.evsu_cleanup_storage where not is_avatar
union all
select 'Push token and login session have different owners', s.email
from public.staff_push_tokens t join auth.sessions a on a.id = t.session_id
join pg_temp.evsu_cleanup_staff s on s.id = a.user_id where t.profile_id <> s.id
union all
select 'Refresh token and login session have different owners', s.email
from auth.refresh_tokens t join auth.sessions a on a.id = t.session_id
join pg_temp.evsu_cleanup_staff s on s.id = a.user_id or s.id::text = t.user_id
where t.user_id is not null and t.user_id <> a.user_id::text;

-- Only the reviewed ownership relationships qualify for automatic deletion.
-- Match table AND columns using the live catalog. Optional Auth tables can be absent.
create or replace temp view evsu_cleanup_links as
with allowed(child_table, child_key, parent_table) as (values
  ('auth.sessions', 'user_id', 'auth.users'),
  ('auth.identities', 'user_id', 'auth.users'),
  ('auth.mfa_factors', 'user_id', 'auth.users'),
  ('auth.mfa_recovery_code_sets', 'mfa_factor_id', 'auth.mfa_factors'),
  ('auth.mfa_recovery_code_sets', 'user_id', 'auth.users'),
  ('auth.scim_users', 'user_id', 'auth.users'),
  ('auth.one_time_tokens', 'user_id', 'auth.users'),
  ('auth.oauth_authorizations', 'user_id', 'auth.users'),
  ('auth.oauth_consents', 'user_id', 'auth.users'),
  ('auth.webauthn_credentials', 'user_id', 'auth.users'),
  ('auth.webauthn_challenges', 'user_id', 'auth.users'),
  ('auth.mfa_challenges', 'factor_id', 'auth.mfa_factors'),
  ('auth.mfa_amr_claims', 'session_id', 'auth.sessions'),
  ('auth.refresh_tokens', 'session_id', 'auth.sessions'),
  ('public.staff_push_tokens', 'session_id', 'auth.sessions'),
  ('public.staff_push_tokens', 'profile_id', 'public.profiles'),
  ('public.in_app_notifications', 'recipient_profile_id', 'public.profiles'),
  ('public.in_app_notifications', 'request_id', 'public.clearance_requests')
)
select fk.oid, fk.confrelid, fk.conrelid, a.child_table, a.child_key
from allowed a join pg_constraint fk on fk.conrelid = to_regclass(a.child_table)
  and fk.confrelid = to_regclass(a.parent_table)
join pg_attribute c on c.attrelid = fk.conrelid and c.attname = a.child_key
join pg_attribute p on p.attrelid = fk.confrelid and p.attname = 'id'
where fk.contype = 'f' and fk.confdeltype = 'c'
  and fk.conkey = array[c.attnum] and fk.confkey = array[p.attnum];

-- Auth's internal tables are versioned by Supabase, outside the app migrations.
-- Follow this project's actual ON DELETE CASCADE paths inside auth. SQL text
-- below is built only from catalog identifiers. Keep physical row IDs private
-- and use UNION so a token reachable through two paths is counted only once.
create or replace temp view evsu_cleanup_auth_paths as
with recursive paths(rel, depth, joins) as (
  select 'auth.users'::regclass::oid, 1,
    'auth.users a1 join pg_temp.evsu_cleanup_staff s on s.id = a1.id'::text collate "C"
  union all
  select fk.conrelid, p.depth + 1, p.joins ||
    format(' join %s a%s on a%s.%I = a%s.id', fk.conrelid::regclass,
      p.depth + 1, p.depth + 1, fk.child_key, p.depth)
  from paths p join pg_temp.evsu_cleanup_links fk on fk.confrelid = p.rel
  where fk.child_table like 'auth.%'
)
select rel::regclass as tbl, format('select a%s.ctid as rid, s.email from %s',
  depth, joins) as row_query from paths
union all
-- Older refresh tokens may lack a session but still carry the owning user ID.
select 'auth.refresh_tokens'::regclass,
  'select t.ctid as rid, s.email from auth.refresh_tokens t join pg_temp.evsu_cleanup_staff s on t.user_id = s.id::text';

create or replace function pg_temp.evsu_auth_rows()
returns table(table_name text, staff_email text, rid tid)
language plpgsql stable as $$
declare path record;
begin
  for path in select tbl, string_agg(row_query, ' union ') as members
    from pg_temp.evsu_cleanup_auth_paths group by tbl
  loop
    return query execute format(
      'select %L::text, s.email, m.rid from pg_temp.evsu_cleanup_staff s
       left join (%s) m on m.email = s.email', path.tbl::text, path.members);
  end loop;
end $$;

-- Bind the reviewed rows (including their owners) to the later locked run.
-- The report exposes only the digest. Auth row versions also change on update,
-- so a fresh sign-in can require another preview.
create or replace temp view evsu_cleanup_review as
select md5(string_agg(entry, ',' order by entry collate "C")) as review_code
from (
  select md5(to_jsonb(a)::text) as entry from pg_temp.evsu_cleanup_app a
  union all select md5(to_jsonb(h)::text) from pg_temp.evsu_auth_rows() h
  union all select md5(to_jsonb(s)::text) from pg_temp.evsu_cleanup_staff s
  union all select md5(to_jsonb(f)::text) from pg_temp.evsu_cleanup_storage f
) members;

create or replace temp view evsu_cleanup_app_tables(tbl) as values
  ('clearance_requests'), ('clearance_approvals'), ('exit_survey_responses'),
  ('audit_log'), ('notification_log'), ('in_app_notifications'), ('staff_push_tokens'), ('profiles');

-- Report unfamiliar side effects before the client reviews files for removal.
-- Ordinary restrictive foreign keys stay enforced by PostgreSQL.
-- Inspect the two additional managed constraints reported by the hosted project.
-- Their names alone do not say whether any selected account has a dependent row.
create or replace temp view evsu_cleanup_checked_fks as
select fk.oid, fk.conrelid::regclass as child_table, c.attname as child_key,
       fk.confrelid::regclass as parent_table, p.attname as parent_key
from pg_constraint fk
join pg_attribute c on c.attrelid = fk.conrelid and fk.conkey = array[c.attnum]
join pg_attribute p on p.attrelid = fk.confrelid and fk.confkey = array[p.attnum]
where fk.contype = 'f' and c.atttypid = 'uuid'::regtype and p.atttypid = c.atttypid
  and (fk.conrelid, fk.confrelid, fk.conname) in (
    (to_regclass('auth.scim_users'), 'auth.users'::regclass, 'scim_users_user_id_fkey'),
    (to_regclass('auth.mfa_recovery_codes'), to_regclass('auth.mfa_recovery_code_sets'),
      'mfa_recovery_codes_mfa_recovery_code_set_id_fkey'));

create or replace function pg_temp.evsu_checked_fk_blockers()
returns table(reason text, detail text) language plpgsql stable as $$
declare link record;
begin
  for link in select * from pg_temp.evsu_cleanup_checked_fks loop
    return query execute format(
      'select distinct %L::text, %L || h.staff_email
       from pg_temp.evsu_auth_rows() h
       join %s p on p.ctid = h.rid
       where h.table_name = $1 and exists (select 1 from %s c where c.%I = p.%I)',
      'Review linked Auth records', link.child_table::text || ' / ', link.parent_table,
      link.child_table, link.child_key, link.parent_key)
      using link.parent_table::text;
  end loop;
end $$;

create or replace temp view evsu_cleanup_all_blockers as
with affected(rel) as (
  select tbl::oid from pg_temp.evsu_cleanup_auth_paths
  union select to_regclass('public.' || tbl)::oid from pg_temp.evsu_cleanup_app_tables
)
select reason, detail from pg_temp.evsu_cleanup_blockers
union all select reason, detail from pg_temp.evsu_checked_fk_blockers()
union all
-- The hosted project has these extra Auth links. An empty link has no
-- deletion effect. If a selected account owns any such rows, keep B blocked.
select distinct 'Review linked Auth records', h.table_name || ' / ' || h.staff_email
from pg_temp.evsu_auth_rows() h where h.rid is not null
  and h.table_name in ('auth.mfa_recovery_code_sets', 'auth.scim_users')
union all
select 'Unreviewed foreign key', fk.conrelid::regclass || '.' || fk.conname
from pg_constraint fk join affected a on a.rel = fk.confrelid
where fk.contype = 'f' and fk.confdeltype in ('c','n','d')
  and not exists (select 1 from pg_temp.evsu_cleanup_links l where l.oid = fk.oid)
  and not exists (select 1 from pg_temp.evsu_cleanup_checked_fks checked where checked.oid = fk.oid)
union all
select 'Unreviewed DELETE trigger', t.tgrelid::regclass || '.' || t.tgname
from pg_trigger t join affected a on a.rel = t.tgrelid
where not t.tgisinternal and t.tgenabled in ('O','A') and (t.tgtype::int & 8) <> 0
  and not (t.tgrelid = 'public.audit_log'::regclass and t.tgname = 'audit_append_only')
union all
select 'Unreviewed DELETE rule', r.ev_class::regclass || '.' || r.rulename
from pg_rewrite r join affected a on a.rel = r.ev_class
where r.ev_type = '4' and r.ev_enabled in ('O', 'A')
union all
select 'Unexpected audit protection', 'public.audit_log.audit_append_only'
where not exists (select 1 from pg_trigger where tgrelid = 'public.audit_log'::regclass
  and tgname = 'audit_append_only' and tgenabled = 'O'
  and tgfoid = 'clearance_private.immutable_audit()'::regprocedure);
commit;

begin isolation level repeatable read read only;
set local search_path = pg_catalog, public;
set local row_security = off; -- Error if RLS would filter our view. Policies stay enabled.
select pg_temp.evsu_check_lists();
-- One report, including zero-count tables. No student credentials, message
-- bodies, delivery addresses or token values. Expand the details in the editor.
with app_counts as (
  select tbl, reference_code, staff_email, count(*) as rows
  from pg_temp.evsu_cleanup_app group by tbl, reference_code, staff_email
), auth_counts as (
  select table_name, staff_email, count(rid) as row_count from pg_temp.evsu_auth_rows()
  group by table_name, staff_email
), report(section, item, rows, details) as (
  select '01 Account details', 'Selected staff', count(*),
    jsonb_agg(jsonb_build_object('email', email, 'role', role, 'active', is_active) order by email)
    from pg_temp.evsu_cleanup_staff
  union all
  select '01 SQL deletes', 'public.' || t.tbl, coalesce(sum(a.rows), 0)::bigint,
    coalesce(jsonb_agg(jsonb_strip_nulls(to_jsonb(a) - 'tbl') order by a.reference_code, a.staff_email)
      filter (where a.rows is not null), '[]') from pg_temp.evsu_cleanup_app_tables t
    left join app_counts a using (tbl) group by t.tbl
  union all
  select '01 SQL deletes', table_name, sum(row_count)::bigint,
    jsonb_object_agg(staff_email, row_count) from auth_counts group by table_name
  union all
  select '02 Will remain', 'Clearance requests', count(*),
    coalesce(jsonb_agg(r.reference_code order by r.reference_code), '[]')
    from public.clearance_requests r where not exists (select 1 from pg_temp.evsu_cleanup_requests g where g.id = r.id)
  union all
  select '02 Will remain', 'Staff accounts', count(*),
    coalesce(jsonb_agg(jsonb_build_object('email', p.email, 'role', p.role, 'active', p.is_active)
      order by p.email), '[]') from public.profiles p
    where not exists (select 1 from pg_temp.evsu_cleanup_staff g where g.id = p.id)
  union all
  select '03 Avatar paths on deleted profiles', 'public.profiles.photo_path', count(photo_path),
    jsonb_agg(jsonb_build_object('email', email, 'path', photo_path) order by email) from pg_temp.evsu_cleanup_staff
  union all
  select '04 Remove separately after review', 'Storage avatar files', count(*),
    coalesce(jsonb_agg(jsonb_build_object('email', email, 'bucket', bucket_id, 'file', name) order by email, name), '[]')
    from pg_temp.evsu_cleanup_storage where is_avatar
  union all
  select '05 Resolve before deleting anything', 'Blockers', count(*),
    coalesce(jsonb_agg(jsonb_build_object('reason', reason, 'detail', detail) order by reason, detail), '[]')
    from pg_temp.evsu_cleanup_all_blockers
  union all
  select '06 Review code for B', review_code, null::bigint, null::jsonb from pg_temp.evsu_cleanup_review
)
-- Keep the final SELECT visible in SQL Editor clients that display only the
-- last statement. This session setting holds only the display-safe report.
select set_config('evsu.cleanup_report', jsonb_agg(to_jsonb(report))::text, false) from report;
commit;
select * from jsonb_to_recordset(current_setting('evsu.cleanup_report')::jsonb)
  as report(section text, item text, rows bigint, details jsonb) order by section, item;
-- END A

-- B. Run A + B together during a quiet period. Writers can briefly wait.
-- First resolve blockers. If A lists avatars, removal via Storage is permanent
-- even if SQL rolls back. Obtain client approval before removing those files,
-- then run A again. Leave other Storage objects alone.
begin;
-- Paste the 32-character code from row 06 of your reviewed report here.
set local evsu.reviewed_code = 'cb1a36991cad7026070f5370b380a9a3';
set local lock_timeout = '5s';
set local search_path = pg_catalog, public;
set local row_security = off;
-- Keep the checked keys in local variables for the duration of this statement.
do $cleanup$
declare
  rel regclass;
  issue record;
  selected_rows jsonb;
  selected_users uuid[];
begin
  lock table public.profiles, public.clearance_requests, public.clearance_approvals,
    public.exit_survey_responses, public.audit_log, public.notification_log,
    public.in_app_notifications, public.staff_push_tokens in share row exclusive mode;
  lock table storage.objects in share mode;
  -- Freeze Auth membership, including nested session/token cascades, for this run.
    for rel in select tbl from pg_temp.evsu_cleanup_auth_paths
      union select child_table from pg_temp.evsu_cleanup_checked_fks order by 1
    loop execute format('lock table %s in share row exclusive mode', rel); end loop;
  perform pg_temp.evsu_check_lists();
    select * into issue from pg_temp.evsu_cleanup_all_blockers order by reason, detail limit 1;
    if found then raise exception '%: %. See section A.', issue.reason, issue.detail; end if;
    if exists (select 1 from pg_temp.evsu_cleanup_storage) then
      raise exception 'Listed avatar files still exist. See the Storage list in section A.';
    end if;
    if current_setting('evsu.reviewed_code') is distinct from
        (select review_code from pg_temp.evsu_cleanup_review) then
      raise exception 'The current deletion list does not match the reviewed code. Run A, review it, and copy its code into B.';
    end if;

  -- Freeze the exact keys before deleting the audit events and their parent rows.
  select jsonb_object_agg(tbl, keys) into selected_rows
  from (select tbl, jsonb_agg(row_key) as keys from pg_temp.evsu_cleanup_app group by tbl) grouped;
  select array_agg(id) into selected_users from pg_temp.evsu_cleanup_staff;
  set constraints public.current_step_exists deferred;
  delete from public.notification_log n
  where (selected_rows -> 'notification_log') ? n.id::text;
  delete from public.in_app_notifications n
  where (selected_rows -> 'in_app_notifications') ? n.id::text;
  delete from public.staff_push_tokens t
  where (selected_rows -> 'staff_push_tokens') ? t.token;

  -- The table lock excludes other writers. Only this named UPDATE/DELETE guard
  -- is suspended, only around the targeted DELETE. Failure rolls the DDL back too.
  alter table public.audit_log disable trigger audit_append_only;
  delete from public.audit_log a
  where (selected_rows -> 'audit_log') ? a.id::text;
  alter table public.audit_log enable trigger audit_append_only;

  delete from public.exit_survey_responses x
  where (selected_rows -> 'exit_survey_responses') ? x.request_id::text;
  delete from public.clearance_approvals a
  where (selected_rows -> 'clearance_approvals') ? a.id::text;
  delete from public.clearance_requests r
  where (selected_rows -> 'clearance_requests') ? r.id::text;
  delete from public.profiles p
  where (selected_rows -> 'profiles') ? p.id::text;
  delete from auth.refresh_tokens t where t.user_id = any(selected_users::text[]);
  delete from auth.users u where u.id = any(selected_users);
  set constraints all immediate; -- Exercise deferred checks even during rehearsal.
end $cleanup$;
-- Change ONLY the following ROLLBACK to COMMIT after checking the client
-- preview and successfully rehearsing. Run A + B again for the permanent pass.
commit;
-- END B

-- C. Standalone, read-only verification. Whole-table totals plus the three
-- target counts (match Part A after rehearsal, all zero after committing).
with codes(code) as (values ('EVSU-H8FJ5CFY'), ('EVSU-BF3610AE'), ('EVSU-FF3VQ6B3'),
  ('EVSU-6AHHGQHT'), ('EVSU-8UJ7LWMR')),
emails(email) as (values ('jetvensonromero@gmail.com'), ('jetvenson.romero@evsu.edu.ph'))
select 'Listed requests' as item, count(*) as remaining from public.clearance_requests where reference_code in (select code from codes)
union all select 'Listed profiles', count(*) from public.profiles where lower(email) in (select email from emails)
union all select 'Listed Auth users', count(*) from auth.users where lower(email) in (select email from emails)
union all select 'All clearance requests', count(*) from public.clearance_requests
union all select 'All approvals', count(*) from public.clearance_approvals
union all select 'All exit surveys', count(*) from public.exit_survey_responses
union all select 'All app audit entries', count(*) from public.audit_log
union all select 'All notification queue rows', count(*) from public.notification_log
union all select 'All in-app notifications', count(*) from public.in_app_notifications
union all select 'All staff device tokens', count(*) from public.staff_push_tokens
union all select 'All staff profiles', count(*) from public.profiles
union all select 'All Auth users', count(*) from auth.users
union all select 'Active Admin profiles', count(*) from public.profiles where role = 'admin' and is_active
union all select 'Active Registrar profiles', count(*) from public.profiles where role = 'registrar' and is_active;
-- END C
