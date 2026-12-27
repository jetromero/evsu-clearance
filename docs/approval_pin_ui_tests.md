# Approval PIN UI

Apply migration 025 (`202612250025_student_approver_snapshots.sql`) after 024.
Deploy `request-approval-pin` as described in `approval_security_setup.md`.
Migration 025 keeps lookup limits and removes approver/delegate names on the server
when `show_approver_names_to_students=false` (default true).

Launch the app:

```powershell
flutter run -d chrome --dart-define-from-file=env/web.json
```

Test with separate staff/Registrar accounts and a test request:

1. Verify, Approve and Final Confirm each open the confirmation dialog followed
   by the PIN sheet. Opening the sheet sends a PIN. Paste six digits; submission
   starts automatically. Duplicate taps must not produce duplicate actions.
2. Wrong PINs show an error. Five wrong attempts disable entry until a new PIN is
   sent. Resend is disabled for 60 seconds; after ten minutes the old PIN expires.
   Cancel leaves the action unsaved. Network/send failures stay visible with retry.
3. Reject still uses remarks and confirmation without a PIN. Approve with hold
   saves the hold, then uses the same approval PIN flow; cancelling approval leaves
   the saved hold visible. Final Confirm with an open hold must fail on the server.
4. On a completed request, Release opens claimant name, ID-check and note fields,
   then confirmation and a separate Release PIN. After success, show Already released.
   The server rejects duplicate releases.
5. After approval, check staff detail and student timeline for the saved name,
   position, date, and acting-for badge. Historical approvals without snapshots
   show their existing dates/roles. Toggle `show_approver_names_to_students` false,
   refresh Check Status, and inspect the lookup response: names must be absent.
6. Set `web_inactivity_minutes=2` in a test project and sign in again. A warning
   appears after one idle minute. Stay signed in or keyboard/pointer activity
   resets it. With no activity, logout clears the session and returns Home. Test
   refresh and returning from a sleeping/background tab. Android has no idle guard.
7. Check phone width, desktop dialogs, keyboard navigation, and six-digit paste.

The existing database defaults require a PIN per action. A configured grace
period remains enforced by the server; the sheet still requests a fresh PIN.
The new Release controls live on completed request details; this phase does not
add a camera/QR scanning screen.
