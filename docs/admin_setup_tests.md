# Admin Setup

Apply migration `202612250028_setup_audit.sql` once after 027 in Supabase SQL
Editor. Configuration changes are recorded in the Admin-only `setup_audit_log`,
including before/after values and actor name. Request audit history stays in its
existing table. No new Edge Function deployment is needed.

Run `flutter run -d chrome --dart-define-from-file=env/web.json`.

Test as Admin:

1. Open Setup. Check Positions and step order, Delegations, Purposes, Document
   types, Hold types, Terms and privacy text, Allowed email domains and Settings.
   Check browser back/refresh and widths from phone to desktop. The fourth Admin
   navigation item reads Setup.
2. Positions shows saved flow order. Reassign a position, cancel once then confirm.
   Verify the replacement receives waiting requests and old approvals keep names.
   Step order is view-only in this phase, as requested.
3. Create a delegation using active staff pickers and start/end dates. Dates mean
   local midnight; the end date is exclusive. Check scheduled/active/expired/revoked
   labels and Acting for badges. Cancel and confirm revocation. Test overlap,
   same-person and end-before-start errors. Verify active delegate queue access.
4. Add/edit/deactivate purposes, documents and hold types. New hold types apply to
   configured positions. INC must retain academic details. Existing requests keep
   saved option labels. Cancel each save once and check no change was recorded.
5. Publish a new consent version. Verify both texts change together and old request
   consent versions survive. Reusing a version must fail.
6. Save comma-separated staff/student domains. Test an invalid domain. Change
   student email policy and verify submission behavior. New staff accounts must
   use an allowed domain; existing accounts continue to work. Database validation
   enforces the staff list even for service-side account creation.
7. Change each boolean setting and minute value. Verify invalid values fail,
   cancel saves, and check the before/after audit rows. PIN and name visibility
   take effect on subsequent server calls; inactivity is loaded when a new staff
   session starts, so sign out/in to test it.
8. Try Setup URLs as Registrar/signatory and try database writes with those
   sessions: denied. Check `setup_audit_log` as Admin for every confirmed change;
   other roles cannot read or write it. A batch Settings save is atomic.
9. Edit input and use Back or refresh: verify discard confirmation. Check loading,
   offline errors and Retry. Verify busy controls prevent duplicate saves.

Automated checks:

```powershell
flutter analyze
flutter test test/role_navigation_test.dart test/staff_admin_screens_test.dart
```

The database regression suite includes migration 028, setting audit records,
Admin-only access and invalid-domain rejection. Hosted email delivery and actual
browser interaction still require the manual checks above.
