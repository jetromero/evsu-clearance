# System audit — December 26, 2026

Read together with [AGENTS.md](../AGENTS.md), [DESIGN.md](../DESIGN.md), and the
[panel test script](panel_test_script.md). This report supersedes the November audit
for the current application. Changes are in the working copy; they have **not been
deployed to the hosted project**. No real student records were changed or test emails sent.

## Findings and fixes

| Priority | Finding | Correction and evidence |
| --- | --- | --- |
| High | An Admin session created through password recovery or an invite could update `app_settings` directly, including disabling approval PINs. The normal Admin RPC checks did not protect this table path. | Migration 030 uses the same active, password-complete, non-recovery role check in the settings RLS policy. The SQL suite reproduces the earlier bypass in a rolled-back transaction and proves both recovery and invite sessions are denied afterwards. |
| Medium | Staff-photo protection depended on permissive policies. A future broad Storage policy for another bucket could accidentally expose photos. | Migration 030 adds restrictive bucket guards for anonymous access, active-user ownership, replacement and deletion. Tests deliberately add an overly broad policy and confirm photos and proofs remain private. No existing public-photo exposure was demonstrated. |
| Medium | Delegates could act but missed step, proof and reminder notifications. Hold-type permissions checked their own position rather than the represented office. | Migration 031 uses effective, date-bounded office authority consistently. Tests cover delegate notices, PIN delivery authorization, expiry/revocation after PIN issuance, deactivation and preserved acting-for history. |
| Medium | A rejected step could retain the previous approver snapshot when resubmission made it pending. | Migration 030 clears current-decision snapshots when `acted_by` is cleared. Earlier audit entries remain intact. |
| Medium | Staff creation checked the allowed email domain only during profile creation, after creating an Auth account. | The Edge Function now rejects a disallowed domain before Auth creation. The database still rechecks its policy. Tests cover exact domains, misleading subdomains and a missing/unreadable setting. |
| Medium | The PIN interface always requested a code even when the server explicitly exempted the action. A lost decision response could leave the dialog offering a retry without the parent screen refreshing. | Added an authenticated policy query that checks current authority; the action still checks everything again. Only explicit server `false` permits proceeding without email. Uncertain responses return to the parent for refresh. Wrong-PIN responses remain failures. Widget tests cover all four actions, cancellation, exemptions and uncertain responses. |
| Medium | Void was specified but not implemented. | Migration 032 and the request overflow action add a required reason, confirmation, server role check, expected status/time check, audit, PIN invalidation and read-only comments/holds. Voided requests leave queues/default archive results/analytics, do not block a replacement, and cannot issue or redeem QR. Original history and files stay intact. A later void takes precedence over a historical release. |
| Medium | OTP and PIN challenge rows had no automatic expiry cleanup, retaining email addresses and old hashes indefinitely. | Migration 030 schedules OTP-row cleanup after one day and PIN-row cleanup after two days. These exceed the active token, cooldown and grace windows. Live cron execution still needs deployment verification. |
| Privacy | Registrar/executive detail responses still included legacy birthdates although the UI no longer used them. | Migrations 030/032 remove that unused field from those authorized responses. The old nullable database column remains, as required. |
| Usability | Admin could resolve holds on the server but had no hold controls on request details. | Admin now sees the same private notes/holds and can resolve with a note; signatory/Registrar server checks remain authoritative. |
| Usability | Completed QR cards lost the reference copy button. A completed result without QR eligibility hid its reference. Released requests looked Completed in the archive. | Restored the shared copy control, kept references visible when QR is withheld, and derived Released from the protected release record for display/filter/export. Voided remains distinct. |
| Usability | Configured flow rows could crowd the reassignment form off screen. Expected workflow refusals appeared as connection errors. | Flow steps are collapsible within the scrollable page. A small allowlist translates known workflow errors without displaying arbitrary database error text. |
| Test/docs | Queue tests bypassed the newer PIN interface, QR fixtures lacked server eligibility, and older docs described birthdate lookup/obsolete review buttons. | Queue tests explicitly simulate the PIN-disabled configuration; dedicated tests exercise required PINs. Updated fixtures preserve QR authority checks. README now describes current reference-only lookup. |

## Security boundaries reviewed

| Area | Result and limit |
| --- | --- |
| RLS and RPC grants | Local migration tests cover application-table RLS, direct writes, role/department/step restrictions, recovery and first-login gates, anonymous denial and private function execution. Public configuration lists are intentionally readable. Service credentials remain server-side. |
| Private attachments | Edge tests cover JPG/PNG/PDF signatures, byte limits, CORS, identity checks and upload cleanup. SQL tests cover reference authorization, reservation/finalization, file count, expiry, authorized metadata and release races. Staff download URLs last 60 seconds. A previously issued signed URL can remain usable until expiry; deactivation cannot retract downloaded copies. Local Storage uses metadata stubs, not the real Storage service. |
| Student identity/rate limits | Code uses hashed challenges, 10-minute expiry, five attempts, resend/send budgets, one-use 30-minute submit tokens, verified-email binding, disposable-domain checks, honeypots and per-IP/device lookup limits. Tests exercise these at Edge and database layers. The deployment must still demonstrate that its ingress overwrites/validates `cf-connecting-ip`; CORS alone does not authenticate native HTTP clients. |
| Approval/PIN | The server checks active role, office/department, current step, delegation window and request/action/session binding. Wrong PIN attempts commit without advancing a request. Concurrent releases create one claim. A UI-hidden button is never the only permission check. |
| Completion/QR | QR contains only the reference. Completion requires all saved steps approved and no open holds. Only Admin/Registrar can verify private QR details or release. Void invalidates previously issued QR. |
| Notifications/export | Reviewed shared email/notification paths, deduplication, generic note/proof text and CSV escaping. Notes, holds, attachment details and requested documents/purpose do not enter notification text. Delivery, Realtime and scheduled jobs need live acceptance. SMTP cannot guarantee exactly-once delivery after an uncertain provider response. |
| Browser/session | Automated tests cover navigation, refresh/session restore, password gates, offline/loading states and compact layouts. Actual multi-user hosted/browser acceptance remains outstanding. |

The approach follows Supabase's guidance on [RLS](https://supabase.com/docs/guides/database/postgres/row-level-security),
[function privileges and search paths](https://supabase.com/docs/guides/database/functions),
and [securing the Data API](https://supabase.com/docs/guides/api/securing-your-api).
Tests establish the cases exercised, not a guarantee against every possible vulnerability.

## Verification record

- Final-schema acceptance suite: **326 checks passed**, covering all five configured routes through email-verification RPCs, submit, reference lookup, Registrar PIN, every saved signatory, notes, hold/proof metadata, resolution, completion, QR and concurrent release. Rejection/resubmission runs at verification, signatory and final-confirmation stages. Deactivation, expired/revoked delegation, void, private detail fields and broad Storage policy cases pass.
- Migration regression coverage: **1,339 checks passed**, including the original seeded flows and configurable order changes. The final acceptance suite follows the saved database order, including a test-configured reorder; it does not hardcode the offices in application logic.
- Edge Functions: **78 tests passed; all 16 entry points type-check**.
- Hosted, non-mutating probes: **36 passed**: one public configuration endpoint, confirmation that public staff signup is disabled, 16 anonymous private-table denials, 10 unauthenticated staff/worker function denials and eight rejected untrusted-origin preflights. These probes request no personal records and do not prove the hosted migration version.
- Flutter: **206 tests passed, three platform-specific tests skipped** on the VM. Chrome then passed **all seven browser tests**, including the browser-only cases (refresh, download, QR rendering and photo processing).
- After the final legacy-birthdate cleanup, all **20 affected repository/workflow tests** passed again and the analyzer remained clean.
- `flutter analyze`: **no issues**. Release website built successfully. Targeted secret scans passed for **207 source/config files** and **44 built web files**. The build emitted a missing Cupertino icon-font warning; no application source uses those icons, but adaptive controls on Apple browsers remain a device acceptance check.

The PostgreSQL harness emulates Auth JWT claims and Storage object metadata. OTP
and PIN values are synthetic; it does not deliver mail. It shortens synthetic
cooldown timestamps to keep the suite practical. Flutter tests use fake repositories
or local HTTP fixtures. **A complete live email → browser → hosted Supabase → claim
test has not been performed.** Staging accounts and inbox access are needed.

## Requirements still incomplete relative to AGENTS.md

| Requirement | Remaining work |
| --- | --- |
| Admin-editable positions and step order | Setup displays configured steps and supports reassignment; it does not provide a full position/flow-order editor. Database configuration works. Preserve the saved steps of existing requests when designing the editor. |
| Signatory notes/holds at any time | Authority exists for staff on the saved flow, but History opens a limited snapshot; the creator cannot reliably reopen full hold controls after their step. Registrar/Admin can resolve now. Add a private, role-checked detail route reachable from History/notifications. |
| Self-delegation when enabled | Server policy exists, default off. A signatory-facing create/revoke screen is missing. Admin delegation works. |
| Staff invitation on initial creation | Creation supplies the verified Admin with a temporary password; it does not automatically email an initial invitation. Admin reset/resend email is a separate action. Agree the handover/invite experience and verify it with an actual inbox. |
| Comment office attribution | Some note rows fall back to “Staff note”; preserve the author's office at posting if the panel expects the historical office alongside every comment. Approval snapshots already exist. |
| Official school configuration | Confirm official documents/purposes, terms/privacy version, programs/terms and office assignments. Replace testing staff domains before launch. Do not treat seed values as approved policy. |
| Existing short references | New references have 12 unambiguous random characters. Legacy rows are preserved. Review `supabase/setup/rotate_existing_reference_codes.sql` and agree communication/reissuance before any rotation; this audit did not rotate references. Legacy QR formats may need reissuance. |
| Live operational acceptance | Real Resend/SMTP delivery, reset redirects, login alerts, bell/Realtime, daily reminders, upload/cleanup workers, actual signed URLs, camera QR, PNG download and Android push require staging/device checks. Verify cron jobs and secrets, not just migration success. |
| Permanent deletion/retention | The manual Admin/DPO-approved deletion procedure and school retention policy remain undefined, as AGENTS.md already notes. Void keeps data; it is not deletion. |

Optional student photographs and Phase 2 analytics remain deliberately out of scope.

## Decisions AGENTS.md should clarify

- Treat possession of a reference/QR as access to that student's status and proof operations. Define a lost/leaked-reference revocation and reissue process, safe logging rules and shared-device handling.
- Resolve the Returnee inconsistency: the configured undergraduate flow includes Returnees, but the “mandatory only” sentence omits them. Confirm Alumni's lack of a Campus Director step.
- “Find my reference” mentions EVSU email, while requests can use personal email. Confirm recovery should use the original verified personal address too.
- Clarify whether ID checked must be true before release, whether an authorization attachment is mandatory for another claimant, and who may decide exceptions. Current release records the entered choice; it does not adjudicate an ID or letter.
- Define which old pending/voided attachments and audit/notification records the school must retain. The existing 180-day attachment rule is tied to completion, so never-completed requests need a policy.
- Confirm how a reassigned office handles open holds created by a departed staff member, whether students receive a generic void notice, and whether Registrar rejection during signatory processing should have a UI control.
- Specify expected behavior when approved staff share devices or a previously signed file URL outlives deactivation by up to its short TTL. Existing files already downloaded cannot be recalled.

## Apply the prepared changes

1. Use a staging project with a backup and migrations through 029. Run the complete
   contents of `202612260030_audit_security.sql`, then `202612260031_delegation_notifications.sql`,
   then `202612260032_void_requests.sql` in Supabase SQL Editor, once each. Each is transactional.
2. Deploy `admin-create-staff` from this source. Shared handler changes are included
   in that function's bundle. Other existing functions must already match the earlier
   deployment guides; none were automatically deployed by this audit.
3. Rebuild the app only after the migrations are present. The PIN interface needs
   `approval_pin_required`; the Void interface needs migration 032.
4. Execute the panel script on staging, then review the remaining decisions before launch.

```powershell
npx.cmd supabase functions deploy admin-create-staff
flutter build web --dart-define-from-file=env/web.json
python tool/check_release_secrets.py build/web
```

These are deployment instructions, not a record that deployment happened.

## Repeat automated checks

Run in the project folder:

```powershell
flutter analyze
flutter test --reporter expanded
flutter test test/web_platform_test.dart --platform chrome --reporter expanded --timeout 45s
npx.cmd --yes --package deno deno task --config supabase/functions/deno.json check
npx.cmd --yes --package deno deno task --config supabase/functions/deno.json test
python tool/check_release_secrets.py
```

The database suite requires an **isolated local PostgreSQL cluster**, with `psql`
and `pg_dump` on PATH. It creates and removes only its uniquely named synthetic
database. Do not point it at a school's database. For this workspace's existing
local test cluster on port 55439:

```powershell
$env:PATH = 'C:\Program Files\PostgreSQL\17\bin;' + $env:PATH
pg_isready -h 127.0.0.1 -p 55439
python -u supabase/tests/run_schema_checks.py --port 55439
```

If that local cluster is stopped, its original data directory is
`.dart_tool/schema_check/data`; start it with `pg_ctl -D .dart_tool/schema_check/data -l .dart_tool/schema_check/server.log -o "-p 55439 -h 127.0.0.1" start`.
The optional `--audit-only` flag repeats the final acceptance checks using the
synthetic snapshot produced by a prior full run.
