# Role tabs and account menu

Role tabs preserve the existing clearance decisions and account-management
actions. The current Staff and Signatory layouts also use the protected History
read from migration 013; see the [staff lists and History guide](staff_lists_and_history.md)
for its setup. No Edge Function deployment is required.

The bottom tabs are:

- Admin: Staff, Requests, Analytics, Positions.
- Registrar: Verify, Confirm, Requests, Analytics.
- Signatory: Pending, History.

Tabs keep their form input, selected academic term, page, and scroll position
when switching away and back. Positions contains the existing position handover
form. Requests and Analytics retain their existing CSV exports. Create staff
account is a floating action on Staff; it shrinks while scrolling down and
expands when scrolling up. Detail and create screens have a back arrow and hide
the bottom tabs until you return.

Verify, Confirm, and Pending badges total all pages of their existing queues.
They reload after decisions and pull-to-refresh; they are not realtime counters.
No badge appears while loading, after a load error, or when the queue is empty.
Counting uses the existing paginated calls, so larger queues take more calls.

The later [staff lists and History update](staff_lists_and_history.md) adds a
protected own-decision History read and daily totals with migration 013. It also
adds compact staff actions, search/filter chips, queue timing and overdue badges.

## Run the checks

From PowerShell in the project folder:

```powershell
flutter analyze
flutter test
```

To open the app on a connected phone or running emulator:

```powershell
dart run tool/prepare_public_config.dart
flutter devices
flutter run -d DEVICE_ID --dart-define-from-file=.dart_tool/public_config.json
```

Replace `DEVICE_ID` with the ID shown by `flutter devices`. Use the existing
public Supabase settings in `.env` and existing test accounts for all three roles.

## Phone checks

1. Home: see one large EVSU logo and no app bar title. Open Staff Login: see a
   back arrow, page title, and one smaller logo in the body. Test both the arrow
   and Android Back. Enter something first to check the discard confirmation.
2. Admin: visit all four tabs. Open Create staff account and use Back to return.
   Scroll Staff down and up to check the floating button. Select a position on
   Positions, visit Staff, and return: the selection should still be there.
3. Admin and Registrar: choose a term in Requests or Analytics, switch tabs, and
   return. Check that the term is retained and CSV export still works. Swipe down
   on each list, including empty lists, to refresh.
4. Registrar: compare Verify and Confirm badges to the queued requests. Verify,
   reject, or complete a test request and check that the corresponding count
   decreases. Test cancelling the completion and rejection confirmation dialogs.
5. Signatory: check Pending and History. Open a pending request, confirm that its
   app bar has only Back and a title, then return. Approve or reject a test request
   and check the Pending badge. With migration 013 applied, History shows only
   that account's own saved decisions.
6. On each role tab, tap the avatar: check the account name and role. Choose Log
   out, cancel once, then confirm. Check the blocking "Signing out..." message,
   return to Home, and working Staff Login back arrow after logout. Sign in with
   another role and check that the previous account's tabs and input are gone.

Automated navigation checks cover the role tabs and access guards, form retention,
multi-page counts and refreshes. Existing tests also cover account creation,
password recovery, logout, clearance decisions, and CSV export.
