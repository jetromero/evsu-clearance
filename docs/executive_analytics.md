# Executive analytics

## Set up Supabase

Apply migrations 001–007 first. In your Supabase project's SQL Editor, create a
new query, paste the complete contents of
`supabase/migrations/202610310008_executive_analytics.sql`, and click **Run**.
For projects managed with Supabase CLI migrations, apply it through your usual
migration workflow instead. Do not re-run the initial schema on an existing project.

This migration adds four read-only SQL views:

| View | Results |
| --- | --- |
| `analytics_terms` | All academic terms, including empty terms, with shiftee and transferee totals |
| `analytics_program_counts` | Shiftee and transferee counts by term and source program |
| `analytics_reasons` | Combined survey reasons by term, highest counts first in the app |
| `analytics_destinations` | Shiftee source program → destination course and department counts |

Counts represent clearance requests across all statuses, including submitted,
rejected, and completed. Resubmitting updates the same request, so it counts once.
If a student submits another request after completing an earlier one, each request
counts separately. These are request counts, not counts of unique students.
Returnees, graduating students, and alumni are excluded.

Destination mapping covers shiftees, since transferees do not select a destination
course in the current request form. “Other” reasons stay grouped as “Other”; the
dashboard does not read written answers or student identifiers.

Each view uses `security_invoker` to retain the underlying table RLS, plus a role
check that permits only active Admin/Registrar accounts with password setup
complete and no password-recovery session. Anonymous users have no view permission.
See [PostgreSQL's view security documentation](https://www.postgresql.org/docs/current/sql-createview.html).
The route and data providers independently check access. Logout clears analytics.

## Run and test

From the project folder:

```powershell
flutter analyze
flutter test
flutter devices
flutter run -d DEVICE_ID
```

Replace `DEVICE_ID` with the ID from `flutter devices`.

1. Sign in as Admin or Registrar and tap **Executive analytics**.
2. Confirm the latest term is selected. Tap **Academic term** and select another
   term from the bottom sheet. Totals, both charts, and the table should change.
3. Compare a populated term with known shiftee/transferee requests. Tap a bar for
   its count. Swipe the bar chart and destination table horizontally as needed.
   Full program names and exact counts also appear below the bar chart.
4. Select an empty term: it should show zero totals and a friendly empty state.
5. Submit a shiftee request using a student test record, a survey reason, and a
   destination course. Pull down to refresh analytics. Its source program, reason,
   and destination counts should each increase by one.
6. Reject and resubmit that same test request; totals should remain unchanged.
7. Disconnect the phone's internet. Check the offline banner, then restore the
   connection and use **Retry** or pull down to refresh.
8. Go back and log out. Sign in as a signatory: there should be no analytics button
   and the `/analytics` route should redirect to the staff home screen.

The migration is tested with the existing isolated PostgreSQL schema harness:
`python supabase/tests/run_schema_checks.py --port YOUR_ISOLATED_TEST_PORT`.
Use a separate disposable local cluster, as described in that script, never a
production database. It checks aggregates, resubmission, empty terms, and backend
access controls. Flutter tests check term selection, charts/table, retry, and gates.
