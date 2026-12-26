# Desktop shell checks

Run the current source with:

```powershell
flutter run -d chrome --web-port=7357 --dart-define-from-file=env/web.json
```

1. Sign in as Admin at a desktop width above 1100px. Open Setup, then Allowed
   email domains. There must be one rail, with Setup active, and a header reading
   “Setup / Allowed email domains”. Bell and avatar stay on the right.
2. Open Notifications, Profile and request details. Each has one rail and the
   matching page/browser title. Back restores the previous page and title.
3. Collapse the rail: width changes from 240 to 72 over 200ms. Items become icons
   with tooltips; counts become maroon dots. Expand again to see labels/counts.
   Refresh and open another screen; the device preference is retained.
4. In a fresh browser profile with no saved preference, use width 1000px: the rail
   starts collapsed. At 1440px it starts expanded. An explicit saved choice wins.
5. Hover rail items, then navigate with Tab and Enter. Hover tint, focus ring and
   active maroon icon/ink label must be visible. No chevrons in the rail.
6. Open `/admin/reassign/domains` directly. It redirects to
   `/admin/setup/domains`. Refresh and browser Back/Forward still work.
7. At phone width (360–390px), confirm the existing bottom tabs, back arrows,
   account menu and page headings remain. No side rail should appear.

Automated coverage includes one-rail nested/pushed routing, breadcrumbs, legacy
redirects, persistence/default widths, phone role tabs and Chrome title updates.
