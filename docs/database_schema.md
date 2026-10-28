# Phase 2: Supabase database

Phase 3 now supplies staff Auth and Admin account-management screens/functions.
After this base schema, also apply `202610280002_staff_account_management.sql`;
it restricts active-status changes to the Auth-aware Edge Function. See
[the deployment guide](staff_auth_deployment.md). Clearance workflow screens and
notification workers remain future work.

## Apply the one migration

1. Open `supabase/migrations/202610280001_clearance_schema.sql` in your editor.
2. Copy the **entire file**, including `begin;` and `commit;`.
3. Open your Supabase project's **SQL Editor**, create a new query, paste, and
   click **Run** using the default database-owner connection.
4. Run it once on a project without these tables. If any statement fails, the
   transaction rolls back. Do not paste individual sections or rerun a successful
   migration; future changes should use a new migration.

This file is prepared locally; it has not been applied to your hosted project.
It contains no passwords, service keys, real staff accounts, or student records.

## What each table does

| Table | Simple explanation |
| --- | --- |
| `profiles` | The staff directory, linked to Supabase Auth accounts: name, email, role, position, department, active status, and required password change. Students have no profile. |
| `positions` | Offices that sign clearances, such as Accountant and Department Head. Department Head authority is limited to the staff member's department. |
| `student_types` | Graduating, Undergraduate, Alumni, and an exempt regular FHE-covered category. Undergraduate requests separately identify a shiftee, transferee, or returnee. |
| `clearance_steps` | The ordered offices for each of the three clearance flows. Admin edits affect new requests. |
| `clearance_requests` | Each student's private request, contact details, birthdate, program, term, reference code, push token, consent, and progress. |
| `clearance_approvals` | A copy of the signatory steps for one request, with each office's pending/approved/rejected result. Existing requests keep their original order when configuration changes. |
| `exit_survey_responses` | A shiftee/transferee's reason, optional required explanation for “Other,” and the shiftee's destination program. Its department comes from the program record. |
| `reasons` | The four dropdown reasons, including “Other.” |
| `departments` | The real campus departments. |
| `programs` | Courses/programs and the department each belongs to. |
| `academic_terms` | Academic term names and dates, plus a switch controlling whether requests are accepted. |
| `audit_log` | An append-only history of submission, verification, approval, rejection, resubmission, and final confirmation: who, what, when, remarks. |
| `notification_log` | Email/push delivery records for trusted future workers: recipient, type, status, attempts, and errors. No SMS. |
| `clearance_private.student_lookup_limits` | An internal counter to slow repeated Student ID/birthdate guesses. Clients cannot read or edit it. |

`student_lookup_limits` is the only extra internal table. Every table, including
that one, has Row Level Security (RLS) enabled.

## Seeded flows

1. **Graduating:** Head/SASO → Librarian Designate → Accountant Designate →
   Department Head → Campus Director → SCO President → NGP Coordinator →
   EVSU-OC Alumni Coordinator.
2. **Undergraduate (Transferee / Returnee / Shiftee):** Head/SASO → Librarian
   Designate → Accountant Designate → SSG President → Department Head → Campus
   Director.
3. **Graduated / Alumni:** Accountant Designate → EVSU Alumni Coordinator →
   Department Head. **No Campus Director**, as clarified by the project owner.

The two Alumni Coordinator labels are intentionally separate position records,
matching the specification. Confirm staff assignment with the school.

The database checks edits at transaction commit: step numbers must be consecutive,
Department Head immediately precedes Campus Director where present, and the
graduating flow ends in the three prescribed offices. Alumni retains its
no-Campus-Director exception. To reorder several rows, do all changes inside one
`begin; ... commit;` transaction so an intermediate order does not fail validation.

Reasons: Financial Difficulties; Academic/Course Difficulty;
Personal/Relocation Reasons; Other.

## Who can access what

| Caller | Allowed access |
| --- | --- |
| Anonymous student | Read safe dropdowns. Submit, check status, and resubmit through the student functions below. No direct access to private tables. |
| Staff/signatory | Read a verified request and its approval/audit timeline only while their position is the current pending step. Department-scoped offices also require the matching department. Approve or reject through the action function. |
| Registrar | Read all requests and surveys; verify genuine submissions, reject, and give final confirmation. Cannot create or manage staff accounts. |
| Admin | Read requests/surveys for administration and future exports. Manage configuration and staff names, position assignments, departments, and active status. Cannot act as a signatory or Registrar using the Admin role. |
| Trusted service role | Used by future Edge Functions for account creation, role/password-flag changes, and notification workers. Never put it in Flutter. |

Inactive profiles and profiles that still require a password change cannot read
private operational data or act on requests. They can read their own profile so
the app can show the correct login/onboarding screen. An Auth user without a
profile has no staff permissions.

The Admin's client cannot insert a profile, change roles, or clear the password
flag directly. A trusted Edge Function must create the Auth user and their profile,
validate the requesting Admin, and verify password setup before clearing
`must_change_password`. The base migration adds the database boundary; Phase 3
supplies those account Edge Functions. Disable public staff sign-up in Supabase Auth.
No Auth trigger trusts signup metadata to create privileged profiles.

## Database functions (RPCs)

The future Flutter screens call these functions through Supabase `.rpc(...)`.

| Function | Purpose |
| --- | --- |
| `submit_clearance_request` | Validates consent, active program/term/type, and required survey answers; creates the request, step snapshot, survey, and audit entry in one transaction. Returns the reference and request ID. |
| `get_student_clearance_history` | Requires Student ID **and** exact birthdate on every call. Returns matching timelines and history, including completed requests. |
| `resubmit_clearance_request` | Requires request ID, Student ID, and birthdate. Returns a rejected request to the rejecting stage while preserving earlier approvals and old rejection history. |
| `act_on_clearance_request` | Requires an active staff/Registrar session. Supports `verify`, `approve`, `reject`, and `confirm`, with role and current-step checks. Reject requires remarks. |

The action function locks the request while updating it so simultaneous actions
cannot approve the same step twice. Direct client updates to requests, approvals,
surveys, audit, and notifications are denied.

Request states are `submitted`, `in_progress`, `awaiting_final_confirmation`,
`rejected`, and `completed`. Registrar verification is recorded with its timestamp,
actor, and audit event before the first signatory can see the request.

Only one active request per normalized Student ID and term is allowed. Rejected
requests count as active and must be resubmitted. Completed records remain in
history; the requirement permits another request after completion.

Resubmission can correct name, email, push token, and survey answers. Student ID,
birthdate, source program, term, and type stay fixed so earlier approvals keep
their meaning. Corrections to those identity/routing fields need a separate
trusted Registrar process in a later phase. Resubmission is allowed even after
the term stops accepting new submissions.

The lookup response intentionally omits birthdate, email, push token, and staff
IDs. Wrong credentials return an empty list. A random reference code is never
accepted as a replacement for Student ID + birthdate. A future completed-screen
QR can encode that reference without exposing private details.

**Security limit of the requested login-free design:** Student ID + birthdate
checks matching knowledge; it cannot prove the caller is the actual student if
someone else knows both. The Registrar must validate submitted identity against
school records. The migration limits lookup/resubmission attempts to 20 per
Student ID per 15-minute window, including unsuccessful lookups. Public deployment
also needs API/Edge abuse protection for submissions and lookups; this SQL throttle
alone cannot prevent broad enumeration, spam, or someone deliberately exhausting
another student's limit. No student passwords or accounts are added.

The privilege design follows Supabase's guidance for
[RLS](https://supabase.com/docs/guides/database/postgres/row-level-security) and
[database functions](https://supabase.com/docs/guides/database/functions): private
tables have explicit grants and policies, privileged functions use an empty
`search_path` with qualified table names, and default public execution grants are
revoked before granting only the intended entry points.

## Configure your real school data

After applying the migration, add real departments, their programs, and academic
terms using the SQL Editor or Supabase Table Editor. A term must have
`accepts_requests = true` to allow new submissions. Actual campus names and dates
were deliberately not invented.

Create the first Admin manually in **Supabase Auth**, then insert a matching
`profiles` row using the Auth user's UUID, role `admin`, name, and email. New
profiles default to `must_change_password = true`; complete actual password
setup before a trusted backend clears it. Never insert Auth users directly with
SQL in your hosted project. Later staff invites belong in the Admin Edge Function.

Privacy consent is required and stored with a notice version and timestamp. The
future form must display that notice and send the version actually shown.

Notification delivery, daily scheduled jobs, login alerts, CSV export screens,
and Flutter integration belong to later phases. Their storage/query foundations
are present, but applying this migration does not send notifications.

## Test in the Supabase SQL Editor

After running the migration, check the seeded steps:

```sql
select s.student_type_code, s.step_order, p.name
from public.clearance_steps s
join public.positions p on p.id = s.position_id
order by s.student_type_code, s.step_order;
```

Expect **17 rows**: 8 Graduating, 6 Undergraduate, 3 Alumni.

The following smoke test creates temporary fake reference data, submits as an
anonymous student, checks correct and incorrect birthdates, verifies a private
table is blocked, and **rolls everything back**. Run the whole block together:

```sql
begin;
insert into public.departments(id, code, name)
values ('00000000-0000-4000-8000-000000000001', 'SCHEMA-TEST', 'Temporary test department');
insert into public.programs(id, department_id, code, name)
values ('00000000-0000-4000-8000-000000000002',
        '00000000-0000-4000-8000-000000000001', 'SCHEMA-TEST', 'Temporary test program');
insert into public.academic_terms(id, code, name, starts_on, ends_on, accepts_requests)
values ('00000000-0000-4000-8000-000000000003', 'SCHEMA-TEST', 'Temporary test term',
        current_date, current_date + 30, true);

set local role anon;
select public.submit_clearance_request(
  p_student_id => 'SCHEMA-TEST-STUDENT', p_student_name => 'Temporary Test Student',
  p_birthdate => date '2000-01-02', p_email => 'test@example.invalid',
  p_program_id => '00000000-0000-4000-8000-000000000002',
  p_academic_term_id => '00000000-0000-4000-8000-000000000003',
  p_student_type_code => 'alumni', p_privacy_consent => true,
  p_privacy_notice_version => 'test-v1'
); -- Expected: submitted, with a random reference_code.

select public.get_student_clearance_history('SCHEMA-TEST-STUDENT', '2000-01-02');
-- Expected: one submitted request with three not_reached signatory steps.
select public.get_student_clearance_history('SCHEMA-TEST-STUDENT', '2000-01-03');
-- Expected: {"requests": []}.

do $$
begin
  begin
    perform 1 from public.clearance_requests limit 1;
    raise exception 'FAIL: anonymous direct access was unexpectedly allowed';
  exception when insufficient_privilege then
    raise notice 'PASS: anonymous direct table access is blocked';
  end;
end;
$$;
reset role;
rollback;
```

The SQL Editor normally runs as database owner and bypasses RLS. Always switch
to `anon` or `authenticated` when testing client permissions; a successful owner
query does not demonstrate that a client can read a table.

## Automated local checks

`supabase/tests/run_schema_checks.py` applies the migrations to a new,
throwaway local database and exercises permissions and workflows. It emulates
Supabase's Auth UUID function and roles, including broad default grants. It does
not connect to hosted Supabase or test real Auth/HTTP behavior.

With an **isolated local PostgreSQL server** already listening on port 55439:

```powershell
python supabase/tests/run_schema_checks.py --port 55439
flutter analyze
```

The test database is deleted at the end. The script must not be aimed at a shared
or hosted database. To create a fresh isolated local cluster when PostgreSQL
is installed and its `bin` directory is on PATH:

```powershell
# Run once to initialize the local test cluster:
initdb -D .dart_tool/schema_check/data -U postgres -A trust --encoding=UTF8 --no-locale
# Start it bound to localhost only:
pg_ctl -D .dart_tool/schema_check/data -l .dart_tool/schema_check/postgres.log -o "-p 55439 -h 127.0.0.1" -w start
python supabase/tests/run_schema_checks.py --port 55439
pg_ctl -D .dart_tool/schema_check/data -m fast -w stop
```

If the local cluster was already initialized during development, skip `initdb`.
It uses local trust authentication for disposable tests only. The normal Flutter
app runs with `flutter run -d DEVICE_ID`. See the Phase 3 deployment guide for
the new staff login and Admin screens.
