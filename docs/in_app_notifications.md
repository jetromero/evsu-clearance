# In-app notifications: database setup

Open [migration 014](../supabase/migrations/202611110014_in_app_notifications.sql),
copy the entire file, and run it once in **Supabase > SQL Editor** as `postgres`.
Migrations 001-013 must already be applied. This is the only new migration to run.
It is safe to run again and does not generate notifications for old audit events.

The Flutter shells now include the bell and notification screen. Run the updated
app after applying this migration. The inbox listens through Supabase Realtime;
pull-to-refresh also reloads it. Admin has its own inbox, but this phase's database
events target Registrars and Signatories, so an Admin inbox may be empty.

Redeploy the existing worker to include the matching inbox item ID in new pushes:

```powershell
npx.cmd supabase functions deploy send-notifications --no-verify-jwt
dart run tool/prepare_public_config.dart
flutter run --dart-define-from-file=.dart_tool/public_config.json
```

Use the project's existing linked Supabase project and worker-secret setup.
Push IDs are looked up again with the signed-in user's access before marking
read or opening a destination. New requests open Registrar Verify; final-ready
items open Confirm; resubmissions open Requests. Signatory step alerts open the
request detail and overdue reminders open Pending. An expired/inaccessible item
falls back to the inbox. A signatory request that has moved on uses the existing
detail screen's unavailable state. Older pushes without an inbox ID open the inbox
for signed-in staff. Test push taps while the app is backgrounded and fully closed,
and test another account on the same phone; it must not open the first account's item.

In the app, also check Today/Earlier groups, unread dots, the live badge on another
device, individual tap-to-read, Mark all as read, empty/error states, refresh, back
navigation, and logout. Students have no bell.

## What it creates

- `public.in_app_notifications`: recipient, type, fixed title/body, optional
  request ID, creation/read timestamps, and an event key for duplicate prevention.
- Own-inbox SELECT and UPDATE RLS. Admin has no exception for reading other inboxes.
  Disabled, password-setup, invite, and recovery sessions have no inbox access.
- Clients can update **only `read_at`**. The server records the first read time;
  clients cannot change recipients, text, request links, creation dates, or delete rows.
- An audit trigger that creates the bell item and queues existing email/push
  delivery in the same transaction. No student names, IDs, birthdates, addresses,
  remarks, or survey answers are copied into message text.
- Realtime publication membership for INSERT and UPDATE subscriptions.
- A daily 90-day cleanup job, at **2 AM Philippine time**.

| Event | Recipient | Type |
| --- | --- | --- |
| New submission | Active Registrars who finished password setup | `new_request` |
| Last signatory approves | Registrars | `ready_for_confirmation` |
| Student resubmits at any rejection stage | Registrars | `request_resubmitted` |
| Verification or an approval advances a request | Current eligible signatory/position holders | `step_reached` |
| Resubmission reopens a signatory step | That step's eligible signatories, plus Registrar above | `step_reached` |
| Daily reminder with work pending at least 120 hours | Eligible signatories with overdue work | `overdue_reminder` |

Department-scoped steps notify only the matching department's holders. Future
steps, inactive accounts, and accounts awaiting password setup receive no alerts.
Final-stage resubmission creates one Registrar resubmission alert, rather than an
additional duplicate final-confirmation alert.

The daily reminder continues to queue email/push for all eligible pending work.
It creates one overdue bell item per recipient per Philippine calendar day only
when at least one current step has waited five full days. Its `request_id` is NULL
because it opens the Pending tab, covering all overdue work. Other events link to
their specific request. The existing five-day rule includes weekends and uses
`became_actionable_at`, not the student's submission date.

An existing `clearance-daily-reminders` schedule is preserved. If absent, the
migration schedules it at 8 AM Philippine time. Email/push delivery still requires
the workers and delivery schedules from [notification setup](notifications_setup.md).
The bell item is saved even when no phone token is registered or delivery workers
are temporarily unavailable.

## Test after applying

Use test requests/accounts. The following SELECT queries only inspect results.
SQL Editor as `postgres` can see all rows; that is expected and does not test RLS.

1. Submit a new clearance request using the app. Inspect recent notifications:

   ```sql
   select id, recipient_profile_id, type, title, body, request_id, created_at, read_at
   from public.in_app_notifications
   order by created_at desc
   limit 30;
   ```

   Expect a `new_request` for each eligible Registrar and no signatory item yet.

2. Verify the request. Expect `step_reached` for its first position. Approve steps
   in order: only the next eligible position should be alerted. At Department
   Head, check that another department's head receives nothing. The last approval
   should produce `ready_for_confirmation` for the Registrar.

3. Reject with a test reason, then resubmit as the student. Expect
   `request_resubmitted` for the Registrar. If rejected at a signatory step, that
   same step also gets `step_reached`; previous approved steps stay approved.
   Repeat this at verification and final confirmation. Inspect title/body to
   confirm the rejection reason and student details never appear.

4. Check that each bell event has its corresponding email and registered-device
   push rows, with no duplicate channel/device entries:

   ```sql
   select n.type, n.recipient_profile_id, q.channel, q.status
   from public.in_app_notifications n
   join public.notification_log q
     on q.deduplication_key like
       n.event_key || ':' || n.recipient_profile_id || ':%'
   order by n.created_at desc
   limit 50;
   ```

5. Test inbox ownership using the SQL Editor query below. Replace the two UUID
   placeholders with a real active staff/Registrar profile ID and a notification
   belonging to a DIFFERENT profile. The final UPDATE should change zero rows.
   `ROLLBACK` keeps this test's changes temporary.

   ```sql
   begin;
   set local role authenticated;
   select set_config('request.jwt.claims',
     '{"sub":"YOUR-PROFILE-UUID","role":"authenticated","amr":[{"method":"password"}]}', true);
   select id, recipient_profile_id, type, read_at
   from public.in_app_notifications;
   update public.in_app_notifications set read_at = now() where read_at is null;
   update public.in_app_notifications set read_at = now()
     where id = 'OTHER-PERSON-NOTIFICATION-UUID';
   rollback;
   ```

   Only your selected profile's rows should be returned/marked. Repeat with the
   other account. Attempts to update `title`, `recipient_profile_id`, or `request_id`
   must fail, even for your own row. Anonymous access must fail. Do not use a
   service-role key for this test, since it deliberately bypasses RLS.

6. In a **test project**, let a pending step reach five days (or backdate only
   that test step's `became_actionable_at`), then run
   `select clearance_private.queue_daily_reminders();` twice as `postgres`.
   Expect one `overdue_reminder` per eligible signatory today. A fresh step,
   completed request, and a different department must not get an overdue alert.
   This function also queues email/push; use test accounts.

7. Confirm the Realtime table and scheduled jobs are registered:

   ```sql
   select pubname, schemaname, tablename from pg_publication_tables
   where pubname = 'supabase_realtime' and tablename = 'in_app_notifications';
   select jobname, schedule, command, active from cron.job
   where jobname in ('clearance-daily-reminders', 'clearance-in-app-cleanup');
   ```

   For a live Realtime test, subscribe with each test account's normal access token
   to INSERT and UPDATE on this table, filtered by `recipient_profile_id`. Generate
   an event and mark it read; only the owning account should receive its row.
   Do not subscribe to DELETE events: Supabase does not apply row authorization
   to deleted records. Refresh the inbox on screen entry/pull-to-refresh so
   retention deletions are reflected.

8. In a test project, change one test notification's `created_at` to 91 days ago.
   Run `select clearance_private.cleanup_in_app_notifications();` as `postgres`.
   That notification should disappear; newer ones should remain. In Supabase Cron,
   check `clearance-in-app-cleanup` run history after its scheduled run as well.

## Local validation

Run `python -u supabase/tests/run_schema_checks.py --port 55439` against the
isolated local test cluster described in [database setup](database_schema.md).
The harness applies migrations, exercises the actual workflow RPCs and RLS roles,
and checks per-event recipients, duplicate protection, privacy, mark-read, and
retention. On Windows without pg_cron it substitutes only the cron job registry;
it does not test cron firing or a Supabase WebSocket server. The publication DDL,
application functions, triggers, and access rules are tested on PostgreSQL.

Implementation references: [Supabase Postgres Changes](https://supabase.com/docs/guides/realtime/postgres-changes)
and [Supabase Cron](https://supabase.com/docs/guides/cron/quickstart).
