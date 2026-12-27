# Admin and Registrar desktop layout checks

Run the updated source:

```powershell
flutter run -d chrome --web-port=7357 --dart-define-from-file=env/web.json
```

1. Open Requests as Admin and Registrar. On a wide desktop, the content can use
   up to 1600px; the detail panel is 520px and the list takes the rest. When
   the available space cannot fit both panels, selecting a row opens a detail page.
2. Check Student, Reference, Program, Type, Status and Submitted columns. The full
   reference remains selectable in monospace; statuses are readable badges/dots.
   Click a header to sort and see its direction arrow. Hover and select a row to
   see the tint and selected fill. Status chips wrap onto extra lines.
3. Open Staff. Headers line up with the cells, the search says “Search name or
   email”, and there is no second “Staff accounts” title. Active/Inactive has a dot
   and label. The More actions button opens the same account actions as before.
4. Open Setup. Check the three groups, eight cards, icons and descriptions. Each
   opens its existing page. Open Allowed email domains: check sentence-case labels,
   captions, 16px field spacing, left alignment, 640px maximum form width and the
   natural-width Save button. Cancel the confirmation if no actual change is intended.
5. Check the other Setup editors for the same desktop field layout. At phone width,
   verify the original lists, navigation, fields and full-width buttons remain.

These are presentation changes; no database migration or Edge deployment is needed.
# Second-round desktop corrections

Run `flutter run -d chrome --web-port 7357 --dart-define-from-file=env/web.json`.

1. Open Admin Requests and Registrar Verify, Confirm, and Requests at 1440–1920px.
   The detail panel is 520px; the list gets the remaining width. Select a row and
   check the detail title, content, overflow menu, and action bar have 24px insets.
2. Rows are 56px, single line. Hover a long student or staff name to see its full
   text. References remain visible. Select a row and check its fill and hover state.
3. Resize the list. Reference/Program/Status widths are 170/90/120. Type/Submitted
   are 110/120 when shown. They hide below 810px (including all lists under 760px)
   because showing all six columns with a 200px Student column needs 810px.
   The split view falls back to a separate detail page when both panels cannot fit.
4. Search for a value with no results in Requests and Staff. The header stays
   above the empty message. Check Signatory Pending and History too.
5. Sort several columns. One arrow appears immediately after the selected header
   label; click again to reverse. Clicking sorted rows still opens the right record.
6. Open Analytics on desktop. Academic term is 320px, Export CSV is compact on
   the right, and Refresh reloads data. Check term selection and CSV contents.
7. At 360–390px, confirm phone request/staff rows, detail actions, and Analytics
   retain their previous layouts and pull-to-refresh wording.

Validation: 28 targeted widget/flow tests pass, including table empty-state and
sort geometry, narrow columns, panel width, desktop analytics refresh, and phone
approval/navigation behavior. No Supabase changes or deployment are needed.

---

