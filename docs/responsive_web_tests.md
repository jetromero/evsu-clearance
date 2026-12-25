# Responsive web checks

Run `flutter run -d chrome --dart-define-from-file=env/web.json`.
Use Chrome device/window sizing at 360, 390, 599, 600, 768, 839, 840, 1024, 1440
and 1920 pixels. Test at 100% and 130% text scale/browser zoom.

The shared classes are compact below 600, medium 600–839 and expanded at 840+.
Student content is bounded to 560; staff content to 1200. Expanded staff layouts
use a 240-pixel side panel; compact/medium retain bottom navigation. The existing
notification/account controls stay in the page header. Pushed staff pages also
have desktop side navigation.

1. As each staff role, resize while switching tabs. Verify selected navigation,
   counts, filters and scroll state survive. Check no page-level horizontal
   scrollbar or clipped controls. Phone filter strips intentionally retain their
   existing horizontal gesture, and the phone destination chart keeps its existing
   internal scrolling table.
2. Admin Staff and Signatory Pending use sortable tables on expanded windows and
   existing rows on phones. Check sorting, search, filters, paging and row actions
   with real data and long names. Use Tab/Shift-Tab, Enter/Space on controls and
   check hover/focus feedback.
3. Registrar Verify, Confirm and Requests: select a row on desktop. Details must
   appear beside the list with actions in the detail footer. Verify/Confirm with
   a PIN, cancel/reject and refresh. On phones, tapping opens the existing full
   detail page. Resize with a selected request and check narrow detail controls.
4. Student Home, Request, Check Status and Login: confirm centered content rather
   than stretched forms. Check long references, QR download, claim instructions,
   terms/privacy, proof file rows and 130% text.
5. Open PIN, account, attachments, comment/hold, INC, release and delegation forms.
   Desktop modals use bounded dialogs; phones retain bottom sheets. Test a short
   browser window, keyboard opening, scrolling inside forms and cancel/discard
   confirmations. Busy actions must remain protected.
6. Desktop AppSelectField opens an anchored popover capped at 320px. Check long
   option lists, arrow keys, Enter, Escape and opening near a window edge. Choosing
   an Other option opens the existing free-text editor before committing it.
7. Enter in a single-line field inside a Form activates its enabled primary action;
   multiline comments retain newlines. Test login, request validation, Setup and
   PIN entry. Esc closes dismissible menus/dialogs; guarded forms keep their
   existing cancel/discard protection.
8. Analytics charts and Setup tiles use two columns where space permits. Check
   empty states and populated charts, destination rows, delegated badges, domain
   lists and every setting at each width. Verify QR manual entry and camera should
   remain usable at phone and desktop widths.

Automated checks:

```powershell
flutter analyze
flutter test test/responsive_layout_test.dart test/staff_layout_test.dart test/role_navigation_test.dart test/qr_claiming_test.dart test/approval_pin_sheet_test.dart
flutter build web --debug --dart-define-from-file=env/web.json
```

The width test checks shared tables/grids without horizontal viewports at sample
widths from 360 to 1920, plus desktop popover Escape and dialog selection. Existing
tests cover phone overflow, navigation, PIN and QR states. Real camera, emails,
all populated Setup forms and browser scrollbar behavior need the manual checks.
