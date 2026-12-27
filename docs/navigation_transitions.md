# Desktop navigation diagnosis and verification

## Code evidence

- `ClearanceApp` already holds one `late final GoRouter`; it is not recreated by
  provider rebuilds. The outer `ShellRoute` owns the rail. Setup subpages already
  belong to the Setup branch; Notifications already belongs to the outer shell.
  There are no root-navigator overrides on those routes. Moving them to a new
  router or replacing push/pop with go would lose useful navigation history.
- Previously GoRoute and shell builders used their default Material pages, so
  Setup and Notifications navigation could animate the complete page/header.
- `SideNavRail.initState` previously called `SharedPreferences.getInstance` then
  `setState`. Its first width came from the window breakpoint, followed by a
  possible saved-width change with a 200ms animation. Startup now reads that
  preference before the first rail frame. Only an explicit toggle animates width.
- Positions' Back fallback was `/admin`, and some Setup editors had `/` as their
  fallback. They now use `/admin/setup`. A real history entry still takes priority.
- Positions options/step data and signed photo URLs used auto-disposed providers.
  Successful navigation preserves mounted routes; caches now also survive repeat
  Setup visits, while their authorization dependencies invalidate private values
  on account/access changes. Cached async data remains visible during refresh.

## Changes

The existing shell and branch structure is preserved. Route pages now use a
page-backed Material route with zero transition duration and no animated wrapper
on expanded web widths. Phones use Material's platform transitions. The same
Page/Route type is retained across width changes: switching MaterialPage to
NoTransitionPage on resize produced duplicate shell keys in a Chrome test and
was replaced with this stable implementation.

The route reads its current declarative Page settings rather than capturing an
old child. This matters when session restoration updates the shell's child.
The rail's state identity survives Notifications push/pop. Branch stacks retain
form/filter state. Setup's landing and Positions scroll views have stable
PageStorage keys. Repeat Positions visits paint cached values immediately and
revalidate in the background. Existing refresh and mutation invalidation remain.

The EVSU logo is decoded during startup. Private staff photos are decoded before
their signed URL is delivered to the avatar, then retained in an account-scoped
provider and Flutter's image cache across navigation. The existing four-minute
URL refresh and logout invalidation remain. First-time photo retrieval still
depends on network availability; initials remain the normal fallback.

## Verification and limits

- 23 targeted widget tests passed: shell identity, parent fallback, saved rail
  choice, resizing, phone navigation, profile behavior, and desktop tables.
- Chrome tests cover browser title/Back, zero desktop transition duration,
  persistent rail state, detail refresh, and public browser integrations.
- `flutter analyze --no-pub`: no issues.
- The requested `flutter run -d chrome --release --web-port=7357
  --dart-define-from-file=env/web.json` could not bind because an existing Dart
  process was serving 7357. It was left running. The normal release app compiled
  and launched on 7358 instead.
- A separate release fixture used the actual app/router/widgets with synthetic
  Admin data and no production mutations. In dedicated headless Chrome at
  1424x905 it performed 30 cycles of Setup → Positions → Back and Setup →
  Notifications → Back: 60 pushes, 60 pops; rail State retained throughout.
  Browser requestAnimationFrame sampling recorded 238 intervals, with one over
  25ms and a maximum of 33.3ms. This is a browser frame-interval proxy, not Flutter
  raster profiling, and there is no measured before-change baseline.

Therefore **zero dropped frames is not established**. The sample shows stable
shell state and mostly regular frame delivery under synthetic data. Live staff
data, private photo loading, server latency, GPU/browser load, and browser Back
after a real refresh still need the acceptance steps below. The synthetic target
is kept outside the production source and the normal release build is restored
after measuring.

## Test on the actual site

Stop the existing Flutter run on 7357 in its original terminal with `q`, then run:

```powershell
flutter run -d chrome --release --web-port=7357 --dart-define-from-file=env/web.json
```

1. Sign in as Admin. Scroll Setup, open Positions, and use the in-app Back arrow.
   Return to the same Setup position. Repeat with browser Back/Forward and the
   other Setup options. Check no rail-width jump or moving header.
2. Pick Positions form values without saving, open Notifications, then Back.
   Check the same values and scroll position. Leave the form normally and verify
   the existing discard confirmation still appears.
3. Search/filter Staff or Requests, scroll, open Notifications, then Back.
   Check the exact list, filters, selection and scroll position remain visible
   immediately, without skeleton replacement.
4. Collapse the rail, refresh, and check its first visible frame is collapsed.
   Repeat expanded below 1100px. Resize between phone and desktop widths and
   check there is one rail, no duplicate-key error, and working navigation.
5. Open `/admin/setup/positions` directly or refresh there. If no previous route
   can be popped, its Back arrow returns to Setup. Repeat for domains/documents/
   purposes/terms. A direct Notifications page falls back to the role's home.
6. With a staff photo, navigate repeatedly and check that logo/photo do not reload
   on each route. Log out and sign in as another user; check private data clears.
7. Record repeated navigation in Chrome DevTools Performance in this release
   build. Inspect frame intervals/long tasks while opening and returning; compare
   with the same machine/browser before claiming a live zero-drop result.
8. On phone widths, verify normal platform transitions, bottom navigation, Back,
   and unsaved-input confirmation remain intact.
