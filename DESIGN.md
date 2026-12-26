# DESIGN.md: EVSU Ormoc Student Clearance (Mobile and Web)

Mobile adaptation of a warm, editorial design system (cream canvas, serif headlines,
humanist sans body, one accent color) using **EVSU maroon** as the accent.
Light mode only. Read this file before building or changing ANY screen.
Product behavior and features live in AGENTS.md; this file is only about how things look.

## 1. Principles
- Calm, polished, academic. Cream canvas, lots of breathing room, one accent color.
- Flat design: color blocks and 1px hairlines, almost no shadows.
- Compact, like a modern chat app: small controls, short rows, bottom sheets for pickers.
- Headlines in serif at regular weight. Bigger serif before bolder weight. Never bold serif.
- Maroon is scarce: primary buttons, active indicators, links, and small badges only.
- No third-party UI kits. Material 3 widgets restyled only through
  `core/theme/app_theme.dart`. Never hardcode colors, fonts, or radii inside screens.
- Do not build marketing patterns (hero bands, pricing cards, footers, mega menus). Desktop
  and tablet layouts follow section 10.
- Brand: EVSU logo only. Never use the Anthropic logo, wordmark, or licensed fonts.

## 2. Color tokens
| Token | Value | Use |
|---|---|---|
| canvas | #FAF9F5 | Page background, inputs, app bar, bottom nav |
| surface-soft | #F5F0E8 | Very soft bands, pressed tint |
| surface-card | #EFE9DE | Summary cards, active tab/chip, badge-pill, skeletons |
| surface-strong | #E8E0D2 | Avatar initials background, emphasized selection |
| hairline | #E6DFD8 | 1px dividers and card borders |
| hairline-soft | #EBE6DF | Faint dividers inside a section |
| input-border | #D9D1C5 | Input and secondary-button borders (more visible than hairline) |
| ink | #141413 | Headlines and primary text |
| body-strong | #252523 | Emphasized text |
| body | #3D3D3A | Default running text |
| muted | #6C6A64 | All meaningful secondary text |
| muted-soft | #8E8B82 | Decorative or disabled only (too light for important text) |
| primary | #800000 | EVSU maroon (replace with the exact hex from the logo) |
| primary-active | #5E0000 | Pressed state |
| primary-disabled | #E6DFD8 | Disabled button fill (text uses muted) |
| on-primary | #FFFFFF | Text on maroon |
| accent-gold | #C9A227 | Very rare highlight only (for example the Completed card accent line) |
| surface-dark | #181715 | Dark card and snackbars |
| surface-dark-elevated | #252320 | Elements on dark surfaces |
| on-dark | #FAF9F5 | Text on dark |
| on-dark-soft | #A09D96 | Secondary text on dark |
| success / warning / error | #5DB872 / #D4A017 / #C64545 | Status dots and icons only |
| success-text / warning-text / error-text | #2E7D46 / #8A6508 / #A12F2F | Status label text (readable contrast) |

Do not introduce any other surface tone (no purple, green, or blue sections).

## 3. Typography (google_fonts)
Serif **Lora** (weight 400 only, negative letter-spacing) for headlines. **Inter** for all UI text.
**JetBrains Mono** for reference codes.

| Token | Font | Size / line height | Weight | Tracking | Use |
|---|---|---|---|---|---|
| display | Lora | 28 / 1.2 | 400 | -0.3 | Home and Login headline |
| screen-title | Lora | 24 / 1.2 | 400 | -0.3 | Screen titles inside the page body |
| section-title | Lora | 20 / 1.25 | 400 | -0.2 | Card titles, status header |
| appbar-title | Inter | 16 / 1.3 | 500 | 0 | App bar title |
| title-md | Inter | 17 / 1.35 | 500 | 0 | Dialog titles, emphasized titles |
| title-sm | Inter | 15 / 1.4 | 500 | 0 | Row titles, list labels |
| body | Inter | 15 / 1.5 | 400 | 0 | Default text |
| body-sm | Inter | 13.5 / 1.5 | 400 | 0 | Secondary text |
| field-label | Inter | 13 / 1.4 | 500 | 0 | Label above inputs (color: muted) |
| caption | Inter | 12.5 / 1.4 | 500 | 0 | Row second lines, status labels, helper text |
| caption-upper | Inter | 11 / 1.2 | 500 | +1.2 | badge-maroon only |
| button | Inter | 15 / 1 | 500 | 0 | Button labels |
| nav-label | Inter | 12 / 1.2 | 500 | 0 | Bottom navigation labels |
| code | JetBrains Mono | 13 / 1.5 | 400 | 0 | Reference codes (16 on the status header) |

No all-caps text except caption-upper inside badge-maroon. Respect the phone's text size
setting up to 1.3x without overflow or clipped text.

## 4. Shape, spacing, elevation
- **Radii:** chips/tabs 8, buttons and inputs 12, standard cards 12, hero/dark/callout
  cards 16, bottom sheets 20 (top corners), badges and avatars full pill/circle.
- **Spacing scale:** 4, 8, 12, 16, 24, 32. Screen padding 16. Label to field 6.
  Between fields 12. Between sections 24 (32 only around the Home hero). Card padding 16
  (20 for dark and callout cards). Icons 20.
- **Tap targets:** at least 48px even when the visual is smaller (use
  `MaterialTapTargetSize.padded` and expanded hit areas).
- **Elevation:** flat with hairlines. Shadow only on the floating action button, bottom
  sheets, and snackbars: `0 1px 3px rgba(20,20,19,0.08)`. Pressed states only
  (primary darkens to primary-active; other items get a surface-soft tint). Hover styling is
  used only in the desktop web layouts (section 10).

## 5. Components
**Buttons**
- `PrimaryButton`: maroon fill, white text, 44px tall, radius 12, button type, optional
  18px icon. Pressed = primary-active. Disabled = primary-disabled fill, muted text.
- `SecondaryButton`: canvas fill, ink text, 1px input-border, same size.
- `AppTextButton`: no fill, ink text. Inline links are maroon and underline on press.
- Icon buttons (`AppIconButton`): borderless and fill-less, 22px icon in ink (muted when
  secondary), 44px hit area, with a soft surface-soft circle only while pressed. NEVER a
  ringed or outlined circle. The global IconButtonTheme must not add borders, so Material
  internals (date picker arrows and edit icon, dialogs, sheets) stay plain too.
- Framed icon button (`AppFilterButton`): used only beside a search field. Same height as the
  field (40px), radius 12, 1px input-border, canvas fill, 20px icon, and a small maroon dot
  when filters are active. Back arrows, bell, export, and copy are plain `AppIconButton`s.
- Buttons that trigger async work show an 18px spinner plus a progress label
  ("Signing in...") and are disabled while busy.

**Inputs**
- `AppTextField`: canvas fill, ink text, body type, 44px tall, radius 12, 1px input-border,
  14px horizontal padding, muted-soft placeholder. Label above (field-label, muted).
- Focus: 1.5px maroon border plus a 3px ring of maroon at 15% opacity.
- Error: error-colored border and a caption helper line in error-text.
- NO character counters (`counterText: ''`) unless within 10 characters of the limit.
- `AppSelectField` (never the Material dropdown): looks like an input with a trailing
  chevron and opens a modal bottom sheet: 20px top radius, drag handle, title, 48px rows,
  a check icon on the selected row, and an "Other" row that reveals a typed-reason field.
- `AppDatePickerField`: looks like an input and opens the native date picker.
  Dates display as "Oct 28, 2026".

**Cards**
- Standard card (`AppCard`): canvas fill, 1px hairline, radius 12, padding 16.
- Summary card (`SummaryCard`): surface-card fill, no border, radius 12, padding 16. In a row
  of stat cards (Pending / Overdue / Done today) use equal widths, 8px gaps, 12px vertical
  padding, and the number in section-title serif above a caption muted label.
  Cards placed side by side never touch each other.
- Never nest a card inside a card. Form screens place fields directly on the canvas.
- Dark card (`DarkCard`): surface-dark fill, on-dark text, radius 16, padding 20. Used ONLY for
  the Completed proof card (and snackbars).
- Callout card (`CalloutCard`): maroon fill, white text, radius 16, padding 20, with a cream
  button. Used ONLY for the Student Home call to action.

**Badges and status**
- `BadgePill`: surface-card fill, ink caption text, pill, padding 4x12. For student type and term tags.
- `BadgeMaroon`: maroon fill, white caption-upper text, pill. For "To verify", "To confirm"
  and unread counts.
- `StatusIndicator` (lists): 8px dot plus a caption label, right-aligned. In progress =
  warning dot + warning-text; Completed = success; Rejected = error; Not yet reached =
  muted-soft dot + muted. "Needs action" is a BadgeMaroon, never a dot (avoids confusion
  with the red Rejected dot). Status is never conveyed by color alone.

**Chips and tabs (category-tab)**
- Chip rows are always left-aligned, never centered, even with only two chips.
- Inactive: transparent fill, muted text. Active: surface-card fill, ink text.
  Padding 8x14, radius 8, button type at 14. Chip rows have 16px edge padding and fade at the
  clipped edge.

**Navigation chrome**
- App bar: canvas, 52px, flat, appbar-title text, back arrow on pushed screens.
  Role screens show the screen title on the left, then the bell (if enabled) and the account
  avatar on the right. No logo and no refresh icon (use pull-to-refresh).
  App bar actions: a borderless 22px bell and a 32px avatar (never larger), 8px apart and
  16px from the right edge; the BadgeMaroon count overlaps the bell's top-right corner.
- Bottom navigation: canvas, 1px top hairline, 64px tall, max 4 items, nav-label text.
  Active item = surface-card indicator pill with a maroon icon and ink label; inactive = muted.
  Count badges use BadgeMaroon.
- Floating action button: extended, maroon, pill, white label; collapses to an icon on scroll;
  only for the main create action ("Create staff account").

**Sheets, dialogs, feedback**
- `AppBottomSheet`: 20px top radius, drag handle, calm and minimal.
- `showAppConfirmDialog`: centered, canvas fill, radius 16, padding 20, title-md, message
  body-sm muted, two equal-width buttons side by side (Cancel = SecondaryButton on the left,
  confirm = PrimaryButton on the right; destructive = error-filled with white text).
- Snackbar: floating, surface-dark fill, on-dark text, radius 12, 16px margin.
- Offline banner: top of the screen, surface-card fill, wifi-off icon, body-sm text, Retry action.
- Loading: skeleton placeholders (surface-card blocks with a soft shimmer) for lists and the
  status screen; a small blocking card with spinner for sign-out; splash (logo + small
  spinner) on app start.
- Empty states (`EmptyState`): 32px muted icon, title-sm, one body-sm muted line, optional
  secondary button.

**Avatars (`AppAvatar`)**
- Circle: 32 in the app bar, 36 in rows, 96 on the profile screen. Photo if available, else
  initials (title-sm on surface-strong). Admin default = EVSU logo on canvas with a hairline
  ring. Staff photos are never shown on student-facing screens.

## 6. Screen patterns
**Home:** no app bar title. At the top, centered: the EVSU logo (about 80px), the display
headline "EVSU Ormoc Student Clearance", and a muted line with the university and campus.
In the middle: ONE maroon CalloutCard whose copy describes only the action inside it
(section-title headline "Need a clearance?", a body-sm line "No account needed. Enter your
details and get a reference code.", and a cream "Request clearance" button). Below it, a
full-width SecondaryButton "Check status". Both are student actions, so neither is labeled
"I'm a Student". Do NOT use a "Welcome / Choose how you would like to continue" card.
Staff access is never inside the student card: pin a centered footer line to the bottom safe
area (Spacer above it) reading "Staff, Registrar, or Admin? Log in", where "Log in" is a
maroon underlined AppTextButton with a 48px tap target. Serif stays on the headline and the
card title; that is intentional in this system.

**Privacy notice on forms:** never show the full notice as a wall of text. Show a two-line
summary in body-sm muted ("We use your details only to process this clearance. Updates go to
the email you provide.") with a maroon "Read full notice" text link that opens the complete
notice in a bottom sheet, followed by the required consent checkbox row. A "Check status" link
sits once, at the bottom of the request form ("Already submitted? Check status", with the
action in maroon and underlined).

**Staff Login and other inner screens:** back arrow only in the app bar (Login body shows the
logo at about 56px above the display headline "Welcome back"). Fields sit directly on the canvas,
then the PrimaryButton, then a "Forgot password?" text link and a muted helper line.
Failed login shows a soft inline error box (error-text on a faint error tint) such as
"Incorrect email or password".

**Forms (for example Request clearance):** each related screen is reachable one way only (no
duplicate links in the app bar and at the bottom); the app bar holds just the back arrow because
the serif screen-title is in the body; a one- or two-line muted intro (rules such as "one active
request per term" appear as inline messages when they apply, not as intro text); fields with
labels above, selects as bottom sheets, a full-width PrimaryButton at the end, and the privacy
notice with its required consent checkbox before submit.

**Status timeline (Check Status):** one card per request (no card inside a card).
- Header: status as a section-title in serif, program (body-sm muted), term (caption muted).
- Reference code: monospace 16 with a copy icon button; shows "Copied".
- Timeline: a 20px status icon on a thin vertical line (check = done, clock = pending,
  x = rejected, empty circle = not yet reached). Beside it the step name (title-sm; muted if
  not yet reached) and ONE caption line below, colored by status: "Approved - Oct 28, 2026",
  "Pending", "Not yet reached". No pill or chip on timeline rows.
- First step is "Request submitted" with just the date (never "Approved").
- Rejected steps show the remarks in a soft surface-card box under the row.
- History: a plain header row (title-sm + chevron that rotates), collapsed by default; entries
  are simple rows with 12px vertical padding, a hairline divider, event name + date.
  No tonal block around the header. Show roles ("Registrar verified"), never staff names.

**Completed proof card:** DarkCard with "Clearance completed" in serif, the reference code in
mono, the completion date in on-dark-soft, and the QR code on a cream rounded square (about 140px).
An optional 2px accent-gold line at the top is the only gold on this screen.

**Lists (all request and staff lists):** FLAT divided lists on the canvas: no card, no fill,
1px hairline between rows, a light surface-soft tint only while pressed.
- Request row (about 60px, 16px side padding, 12px vertical padding, one shared left edge):
  line 1 student name (title-sm) left and status right; line 2 caption muted: reference code
  (mono) - program CODE (for example BSEE, never the full program name) - student type.
  Ellipsis only at the end of line 2. Full details live on the detail screen.
  Registrar queue rows (Verify and Confirm tabs): the right side shows the waiting time
  ("2 days") instead of a status, with an amber dot when overdue (5 or more calendar days at
  that step). Queues are sorted oldest first and have NO status chips, because every row has
  the same status. Never show a chip or control that cannot change what is on screen.
- Staff row (about 64px): 36px AppAvatar, name (title-sm), email (caption muted, one line),
  position (caption), status badge on the right.
- List header: one row with a 40px search field (search icon inside, hint "Search name, ID or
  code", no label above, 1px maroon focus border) and a filter icon button that opens a bottom
  sheet and shows a small dot when filters are active; then the chip row; then one caption muted
  line with the result count and current term, and Export CSV as an icon button on its right.
- Row actions never appear as buttons inside rows: tapping a row opens a detail screen or a
  bottom sheet.

**Detail screens (request, signatory pending):** content scrolls; a fixed bottom action bar
(canvas, 1px top hairline, 16px padding) holds the actions: Reject (SecondaryButton) and
Approve (PrimaryButton), Verify/Reject, Confirm, or Review rejection depending on the role.
Every action opens a confirm dialog.

**Signatory Pending:** a summary strip of three small SummaryCards (Pending, Overdue,
Done today), oldest request first, a waiting-time caption per row, and an amber dot for overdue.

**Notifications (staff bell):** bell icon button left of the avatar with a BadgeMaroon count.
The screen uses grouped flat rows (Today / Earlier): a 36px surface-card circle with a type icon,
title-sm, one-line body-sm muted, "2h ago" caption, and an unread maroon 8px dot.

**Analytics:** summary cards on surface-card, charts with fl_chart using maroon, gold, and muted
neutrals only, horizontal bars for rankings, and a "Not enough data yet" empty state.

## 7. Accessibility
- Maroon on cream and ink on cream pass contrast. Use `muted` (not `muted-soft`) for any text
  people need to read. Hairlines are decorative; inputs use `input-border`.
- 48px minimum tap targets, semantic labels on every icon-only button, visible focus ring.
- Respect system text scale and reduced motion. Animations are short (150-250ms) and subtle.

## 8. Do / Don't
**Do:** cream canvas everywhere; serif headlines at weight 400; reuse the shared widgets;
change colors only in the theme; keep rows compact and aligned on one left edge.
**Don't:** pure white or cool-gray backgrounds; bold serif; blue or cyan accents; maroon on
everything; extra surface tones; cards inside cards; Material dropdown popups; character
counters; shadows on regular cards; pills inside lists; hardcoded styles in screens.

## 9. Shared widgets to build and reuse
AppCard, SummaryCard, DarkCard, CalloutCard, BadgePill, BadgeMaroon, StatusIndicator,
PrimaryButton, SecondaryButton, AppTextButton, AppTextField, AppSelectField,
AppDatePickerField, SearchField, FilterChipRow, RequestRow, StaffRow, StatusTimeline,
AppAvatar, EmptyState, SectionHeader, AppBottomSheet, BottomActionBar, showAppConfirmDialog,
AppSnackbar, OfflineBanner, SkeletonBox. For desktop web also: AdaptiveShell, SideNavRail,
AppDataTable, MasterDetailLayout, AppDialogOrPanel.

## 10. Responsive and desktop web
One codebase and one design system: the same tokens, fonts, and components, with layouts that
adapt to the window width using Material 3 size classes: **compact** under 600 (phones),
**medium** 600 to 839 (large phones sideways, small tablets), **expanded** 840 and up
(laptops and desktops). Phone layouts stay exactly as described in the sections above.

- **Content width:** student screens (Home, Request, Check Status, Login) sit in a centered
  column, max 560 wide, with the canvas color around it on medium and expanded. Staff screens
  use up to 1200 wide, centered. Nothing stretches edge to edge on a big monitor, and nothing
  scrolls sideways from 360 to 1920 wide.
- **Navigation:** compact keeps the bottom navigation. Expanded replaces it with a left side
  panel (`SideNavRail`, 240 wide, canvas fill, 1px hairline on its right edge): the EVSU logo
  and app name at the top, items 44px tall with icon + label (active = surface-card pill with a
  maroon icon), and the bell, avatar, and Log out in the content header or panel footer.
  No bottom navigation on expanded. The same tabs and badges as on phones.
- **Lists:** on expanded, request and staff lists become tables (`AppDataTable`): sticky header
  row (caption, muted, sortable), 48px rows, hairline dividers, columns such as Name, Reference
  code, Program, Type, Status or Waiting, Submitted. The search and filter controls sit in one
  toolbar row above. Compact and medium keep the two-line rows.
- **Master-detail:** on expanded, the Registrar queues and the Requests tab show the list on the
  left (about 420 wide) and the selected request's detail on the right, with the actions in the
  detail's footer bar, instead of navigating to a new screen. On compact the detail is its own
  screen.
- **Sheets and dialogs:** on expanded, bottom sheets become centered dialogs (max 480 wide,
  radius 16) or right-side panels (420 wide) for filters and forms (`AppDialogOrPanel`).
  Confirm dialogs stay centered. `AppSelectField` opens a popover menu anchored under the field
  (max height 320) instead of a bottom sheet.
- **Forms:** single column, max 560. The Admin's create-staff form may use two columns on
  expanded.
- **Analytics:** summary cards up to four across and charts in two columns on expanded.
- **Pointer and keyboard (web only):** hover tint (surface-soft) on rows, buttons, and nav items,
  pointer cursor on clickable items, the visible focus ring (3px maroon at 15%), sensible tab
  order, Enter submits forms, Esc closes dialogs, and reference codes are selectable. Controls
  may be 40px tall on expanded; touch targets stay 48px on compact.
- **Browser behavior:** back, forward, and refresh work (path URLs, session restored after a
  refresh), each screen sets a page title, the favicon is the EVSU logo, and there is a friendly
  "page not found" screen.

### Desktop shell and table rules (added after testing the web build)
These rules override anything above that conflicts with them.
- **One shell, one navigation.** The side navigation is drawn once, by the shell route.
  Nested or pushed screens (Setup subpages, Notifications, request details) render only their
  own content inside the shell and NEVER add a second navigation list or logo panel. A screen
  never shows two navigation lists at the same time.
- **Rail items:** always an icon plus a label (no chevrons). Active item = surface-card pill with
  a maroon icon and ink label; hover = surface-soft tint; visible keyboard focus ring; badges
  (counts) as BadgeMaroon.
- **Collapsible rail:** a 44px toggle at the top of the rail. Expanded = 240 wide; collapsed = 72
  wide with icons only (tooltip with the label, active pill kept, counts shown as a small maroon
  dot). The choice is remembered on this device. Under 1100px wide the rail starts collapsed.
  Animate 200ms.
- **Header and titles:** the header shows the page title on the left (a breadcrumb such as
  "Setup / Allowed email domains" on subpages) and the bell and avatar on the right. Do not repeat
  the same title as a second heading right under it. The browser tab title always matches the
  screen ("Staff | EVSU Clearance", "Notifications | EVSU Clearance").
- **Width:** tables and master-detail screens use the full width of the content area (max 1600),
  not a 1200 column. Settings and forms are max 640, left-aligned with the page header. Detail-only
  pages are max 880.
- **Tables:** header cells are left-aligned with their column's cells (numbers right-aligned).
  The reference number is never truncated (mono, at least 170px). Names truncate with an ellipsis.
  The status column uses StatusIndicator or BadgeMaroon, never raw database values such as
  "submitted". Rows have a hover tint and, when selected, a surface-card fill. Sortable headers
  show an arrow. A row's actions live behind a "more" icon button at the end of the row.
- **Master-detail on expanded:** the list takes about 45% of the width (min 520) and the detail
  panel the rest (min 520). If the screen is narrower than 1100, show the list and open the detail
  as its own screen.
- **Chip rows on desktop** wrap onto a second line instead of being clipped.
- **Setup landing page:** grouped cards (icon, title, one-line description) in two columns under
  group headings: "People and flow" (Positions and step order, Delegations), "Request form"
  (Document types, Purposes, Terms and privacy text), and "Rules" (Hold types, Allowed email
  domains, Settings).
- **Desktop forms:** sentence-case labels ("Allowed student email domains"), a caption helper line
  under each field, 16px between fields, and the primary button at its natural width, left-aligned.
- **Search placeholders** say what is searched ("Search name or email" for staff).

### Desktop corrections (second round of testing)
These rules override anything above that conflicts with them.
- **Brand label in the rail:** "EVSU Clearance" uses the theme's title-sm style (Inter 15/500, ink),
  and every text in the rail must sit under the app theme (never a bare Text outside Material). It
  must never appear in a default red style with a yellow underline. It is centered under the logo
  (logo about 56px), wraps to two lines at most, and is hidden when the rail is collapsed.
- **Rail items and badges:** every item sits in the same 48x48 slot with the icon centered at the same
  x position, in expanded and collapsed states. A count or dot is an overlay on the icon's top-right
  corner (Stack/Positioned), so it never shifts the icon or changes the layout.
- **Table rows:** 56px tall, single line, 12px vertical padding. The Student column is flexible
  (min 200) and takes the leftover width; the other columns have fixed widths (Reference 170,
  Program 90, Type 110, Status 120, Submitted 120). Long names end with an ellipsis and show the
  full name in a tooltip on hover. Hide the Type and Submitted columns when the list is narrower
  than 760px.
- **Master-detail widths:** the detail panel is 520 wide (clamp 480 to 600) and the list gets all the
  remaining width, so names are fully visible. Inside the detail panel the content is left-aligned
  and fills the panel with 24px padding, so the header, the "more" menu, the content, and the bottom
  action bar all share the same left and right edges (no centered narrow column).
- **Empty states in tables:** the table header row always stays visible and the message ("No
  matching requests") appears below it, centered in the table body. Never put the message above the
  header.
- **Sort arrows:** shown only on the sorted column, directly after its label, never between two
  headers.
- **Touch-only wording:** hints such as "Pull down to refresh" appear only on touch devices (phone
  or tablet layouts). On desktop web, show a small Refresh icon button in the toolbar instead.
- **Analytics on desktop:** controls are compact: the term selector is at most 320 wide and Export
  CSV is a small secondary button aligned right in a toolbar row (not full width). Summary cards sit
  in a grid and charts in two columns; the chart title and legend sit above the chart.

### Navigation transitions and back behavior
- **Only the content area transitions.** On expanded widths the side rail and the header never
  animate or reload when moving between screens. Nested screens (Setup subpages, Notifications,
  request details) are child routes of the shell, so only the content area changes, with a short
  fade (about 120ms) or no animation. Never use a full-screen slide or zoom transition on desktop
  web. Phones keep the platform default.
- **Back returns instantly.** Going back shows the previous screen immediately from cached data
  (stale-while-revalidate: refresh quietly in the background, with no skeleton flash), with the
  scroll position and filters kept. If there is nothing to go back to (refresh or a direct link),
  Back goes to the parent route (for example Setup).
- **No layout jump on load.** The rail's collapsed or expanded state is read before the first frame,
  so it never flashes from one width to the other. The logo and avatar are preloaded so they do not
  pop in.
- **Performance check:** judge smoothness in a release build (`flutter run -d chrome --release`),
  because debug builds on the web are much slower than the real site.

## 11. Components added for the panel recommendations
- **OtpField:** six equal boxes that together span the full width of the column (8px gaps, 52 tall, radius 12,
  digits vertically centered and never clipped: text height 1.0 and no extra vertical padding; 1px input-border, 1.5px maroon
  border plus the focus ring when active), numeric keyboard, auto-advance, backspace goes back,
  paste fills all six. Below it: a "Resend code" text button with a 60 second countdown (caption,
  muted) and an error line in error-text. Auto-submits when the sixth digit is entered.
- **ApprovalPinSheet:** AppBottomSheet (centered dialog on expanded) with the title "Confirm it's
  you" (title-md), a body-sm muted line "We sent a 6-digit PIN to your email", the OtpField, a
  PrimaryButton named after the action ("Approve", "Verify", "Confirm", "Release") and a
  SecondaryButton "Cancel".
- **FileUploadTile:** a 1px dashed input-border area (radius 12, padding 16) with an upload icon
  and "Add photo or PDF" (body-sm), caption muted "JPG, PNG or PDF, up to 5 MB". Chosen files show
  as rows: icon, name (ellipsis), size caption, AppIconButton to remove, and a 2px maroon progress
  bar while uploading. Uploaded files can be tapped to open a preview.
- **HoldBanner:** SummaryCard-style box (surface-card, radius 12, padding 12) with a warning dot,
  title-sm "Needs action", body-sm text, and a caption "5 days left" (error-text when overdue).
  Resolved holds are muted with a check icon and the resolved date.
- **CommentRow:** caption muted line "Accountant Designate - Oct 28, 2026", then body text. Hold
  comments use the HoldBanner instead.
- **ApproverLine:** caption "Approved by Name, Position - Oct 28, 2026" with the name in ink. When a
  delegate acted, add a BadgePill "Acting for Name".
- **DelegationBadge:** BadgePill "Acting for Name" shown on queue headers and request rows.
- **QrCard:** DarkCard containing the QR on a cream rounded square (about 180px), the reference
  number in mono (on-dark), the completion date (on-dark-soft), a cream "Download QR" button, and
  a muted line "Not transferable. Do not share this QR."
- **QrVerifyResult:** a large status icon (success or error color) with a section-title in
  serif ("Valid clearance", "Not valid", "Already released"), a Details block (student, status,
  completion date, approvers), and a PrimaryButton "Release" when allowed.
- **TermsConsentRow:** checkbox row like the privacy consent, with a maroon "Read terms" link that
  opens the terms in a bottom sheet (dialog on expanded).