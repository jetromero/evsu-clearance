# Cloudflare web deployment

Prepared and locally verified on Dec 27, 2026. No site was published and no
hosted Supabase settings were changed. `flutter analyze` passed; three Flutter
font/public-configuration tests and nine Python hosting/scanner tests passed.
The full staging deployment script passed with `-DryRun` in a temporary clean
checkout using an isolated Node 22.22.0 runtime. The original checkout correctly
stops on `.env` and `android/key.properties`; neither file was moved or deleted.
The release was served through Wrangler locally: deep-link navigation, no-store
and noindex headers, and Chrome rendering without Google Fonts requests or CSP
errors were verified. Live email/PIN, staff sessions, QR camera and hosted
rollback remain post-deploy smoke tests. No exact live workers.dev URL is claimed
before deployment; the script prints its actual URL-specific settings afterward.

Use **Workers Static Assets with Wrangler**, with two separate Workers. This is
Cloudflare's current static-site deployment path; Flutter already builds the
whole website, so a Worker script or application server is unnecessary. Supabase
continues to enforce authentication, RLS, Storage access and approval authority.
See [Workers Static Assets](https://developers.cloudflare.com/workers/static-assets/)
and [SPA routing](https://developers.cloudflare.com/workers/static-assets/routing/single-page-application/).

Nothing in this setup contains a Cloudflare token or account ID. Wrangler obtains
access through its interactive login, outside this repository. Preview URLs are
disabled: use the stable staging URL for testing, not wildcard Auth/CORS rules.

## Environments: keep the databases separate

| Target | Worker name | Public configuration | Supabase project |
|---|---|---|---|
| staging | evsu-clearance-staging | env/web.staging.json | Current TEST project |
| production | evsu-clearance-production | env/web.production.json | Separate, fresh project, not configured yet |

Both JSON files are git-ignored. Their example files are committed. Each accepts
**only** `SUPABASE_URL` and `SUPABASE_ANON_KEY` (anon or publishable key). They must
never contain service-role keys, mail credentials, tokens, or account IDs.
The local staging file was copied from the existing public `env/web.json`. The
production file deliberately contains placeholders and cannot pass validation.
The script also refuses identical Supabase URLs across the two files.
Do not copy staging's values into production. A fresh production database needs
the project's migrations, school configuration, private buckets, Edge Functions
and server secrets before production acceptance testing.

The workers.dev subdomain belongs to your Cloudflare account and is not known
before login/deployment. Do not guess it. The script reads Wrangler's structured
deployment result and prints the **exact settings for that environment**. Wrangler
stays attached to the terminal so first-time registration prompts work.

## Run these steps in order (PowerShell, project folder)

1. Install the current Node.js LTS from [nodejs.org](https://nodejs.org/en/download).
   Reopen PowerShell. The checked-in script pins Wrangler **4.177.0**, which needs
   Node **22.19.0 or newer**. This computer had 22.15.1 during preparation.
   Flutter, Git and Python 3 must also be on PATH.

   ```powershell
   node --version
   flutter --version
   python --version
   git --version
   ```

2. Keep private local configuration outside the repository. The strict deploy
   gate currently detects `.env` and `android/key.properties`. Even a public-only
   `.env` is blocked by filename; web builds use the two JSON settings instead.
   Preserve the files rather than deleting them:

   ```powershell
   $privateConfigDir = Join-Path $env:USERPROFILE 'evsu-clearance-private'
   New-Item -ItemType Directory -Path $privateConfigDir -Force | Out-Null
   Move-Item -LiteralPath '.env' -Destination (Join-Path $privateConfigDir 'clearance.env')
   Move-Item -LiteralPath 'android/key.properties' -Destination (Join-Path $privateConfigDir 'android-key.properties')
   ```

   Run those moves only for files that still exist. Do not overwrite an earlier
   backup. Restore `android/key.properties` to its original location when doing an
   Android release, and move it outside again before a web deployment. The web
   build does not need it. If the scanner identifies another private file, move
   it outside too; if a real credential was committed, rotate it before deploying.

3. Review `env/web.staging.json` locally: it must point to your **TEST** project.
   On a new checkout only, create it with:

   ```powershell
   Copy-Item env/web.staging.example.json env/web.staging.json
   notepad env/web.staging.json
   ```

4. Log into Cloudflare. Select the intended account if Wrangler asks. No token or
   account ID needs to be copied into the project.

   ```powershell
   npx.cmd --yes wrangler@4.177.0 login
   npx.cmd --yes wrangler@4.177.0 whoami
   ```

   First deployment only: your account also needs a `workers.dev` subdomain.
   The two Worker names do not create this account-level suffix. When Wrangler
   asks whether to register one, answer **yes**, then choose an available name
   (for example `evsu-clearance`). Both sites use that suffix:
   `evsu-clearance-staging.YOUR-SUBDOMAIN.workers.dev` and
   `evsu-clearance-production.YOUR-SUBDOMAIN.workers.dev`.
   Alternatively, complete setup in **Cloudflare Dashboard > Workers & Pages**
   using the onboarding link Wrangler printed. Registration is done once.

5. Validate without publishing, then deploy staging:

   ```powershell
   .\scripts\deploy-web.ps1 -Env staging -DryRun
   .\scripts\deploy-web.ps1 -Env staging
   ```

   Run directly in a normal PowerShell terminal. Do not pipe the script to
   `Tee-Object`, assign its output to a variable, or redirect it to a log during
   first-time setup: Wrangler needs an interactive terminal for account/subdomain
   prompts. A non-interactive CI job must have its subdomain registered beforehand.

   Each invocation validates public configuration, scans the repository, runs
   `flutter analyze`, builds a release, prepares headers, scans both `build/web`
   and the target snapshot, then runs Wrangler. Every nonzero exit stops it.
   `-DryRun` uses Wrangler's `--dry-run`; it does not upload a site.
   The command uses `npx.cmd` intentionally for Windows PowerShell.
   It temporarily selects UTF-8 console encoding to keep Flutter/Wrangler symbols
   readable, and restores the previous encoding when finished. Deployment URLs
   are read from a temporary structured result, which is deleted afterward; no
   token or account ID is added to the project configuration.

   The Flutter build uses
   `flutter build web --release --dart-define-from-file=env/web.staging.json`, plus
   `--csp --no-web-resources-cdn` and `--pwa-strategy=none` when supported. Newer
   SDKs supporting `--web-content-hash` automatically get that flag too. There is
   no SDK upgrade hidden in this script.

6. Copy the actual URL printed by Wrangler. The deploy script prints the exact
   Auth and CORS settings too. Configure the TEST Supabase project as below, then
   perform the smoke tests. No Supabase database changes occur in the deploy script.

7. Production comes later: create the fresh Supabase project and its backend,
   fill `env/web.production.json` using that project's two public values, then:

   ```powershell
   .\scripts\deploy-web.ps1 -Env production -DryRun
   .\scripts\deploy-web.ps1 -Env production
   ```

   Set the production project's Auth/CORS URLs from **its own** Wrangler output.
   Do not promote staging's JSON or its Supabase secrets. Each target has a separate
   upload directory under `build/cloudflare/`, preventing accidental reuse of
   staging headers/configuration for production.

## Exact Auth and CORS settings after the URL is available

Use the printed **scheme + host**, with no path or trailing slash, as `S` for
staging and `P` for production. For example, the shape is
`https://evsu-clearance-staging.<your-workers-subdomain>.workers.dev`; the angle
bracket text is a placeholder, never an address to paste into Supabase.

In **Supabase > Authentication > URL Configuration**:

| Setting | TEST project | Fresh production project |
|---|---|---|
| Site URL | `S/` | `P/` |
| Redirect URL | `S/auth/reset-password` | `P/auth/reset-password` |
| Development redirect | `http://localhost:7357/auth/reset-password` | Not needed |
| Android redirect (preserve support) | `ph.edu.evsu.clearance://auth/reset-password` | Same, if the Android app uses this project |

The app's Forgot password flow already derives its callback from the current
website origin. Admin-sent reset emails use `STAFF_PASSWORD_RESET_REDIRECT`.
Use exact paths, not `**`/wildcard redirects. See
[Supabase redirect URLs](https://supabase.com/docs/guides/auth/redirect-urls).

After replacing the one placeholder with the **actual printed staging URL**, run:

```powershell
$stagingOrigin = 'PASTE_EXACT_STAGING_ORIGIN_HERE'
$stagingUri = [uri]$stagingOrigin
if ($stagingUri.Scheme -ne 'https' -or $stagingUri.GetLeftPart([System.UriPartial]::Authority) -ne $stagingOrigin) {
    throw 'Use only https://host, with no path or trailing slash.'
}
npx.cmd supabase secrets set "ALLOWED_WEB_ORIGINS=$stagingOrigin" "DEVELOPMENT_WEB_ORIGINS=http://localhost:7357" "STAFF_PASSWORD_RESET_REDIRECT=$stagingOrigin/auth/reset-password" --project-ref lkfukjomwjdanasnretx
```

That project ref is the existing TEST project, not production. If other approved
TEST site origins already exist, preserve them in the comma-separated
`ALLOWED_WEB_ORIGINS` value. Never add the production site to the TEST project.
On the fresh production project set `ALLOWED_WEB_ORIGINS=P`,
`STAFF_PASSWORD_RESET_REDIRECT=P/auth/reset-password`, and leave
`DEVELOPMENT_WEB_ORIGINS` empty. Do not put either origin in Flutter's JSON files.

The current shared `supabase/functions/_shared/platform.ts` already reads these
origin secrets. It matches exact origins (including port), refuses wildcards,
handles preflight before authorization and preserves existing endpoint security.
Development origins accept loopback HTTP only. Secret changes do not require a
code change. If the hosted functions are older, deploy the checked-in functions
to the TEST project before testing:

```powershell
npx.cmd supabase functions deploy --project-ref lkfukjomwjdanasnretx
```

Use the fresh project's own ref for its initial backend deployment. Keep the
existing function-specific JWT settings in `supabase/config.toml`; do not add a
blanket `--no-verify-jwt`. This web setup does not replace mail, OTP, PIN or worker
secrets, and does not alter RLS, Storage policies or approval rules.

## Hosting, caching and CSP

- `assets.not_found_handling = "single-page-application"` makes browser refreshes
  on `/student/status`, `/admin/setup/positions`, `/notifications` and the Auth
  reset route serve the application. The redundant Pages `_redirects` is removed
  from deployment output. Cloudflare's native SPA fallback can also return HTML
  for a missing asset; `nosniff` prevents executing that HTML as JavaScript.
  Real client-side authorization still applies after startup.
- Default response caching is **`no-store, max-age=0`**, including HTML, bootstrap,
  manifests, unversioned JavaScript and service-worker files. The current Flutter
  3.35.5 SDK does not content-hash its web assets. They must not be immutable.
- A content-hashed asset receives **one year + immutable** only when its filename
  contains the actual SHA-256 prefix of its bytes. The generated exact-path rule
  detaches the broad cache header before replacing it. HTML and service workers
  remain non-cacheable even if hashed. Preparation stops if Cloudflare's 100-rule
  limit would be exceeded. Do not add a Cloudflare Cache Everything override.
- New builds do not register Flutter's offline cache. A small retirement worker
  remains at `/flutter_service_worker.js`: existing browsers updating an old
  Flutter worker clear only the three legacy Flutter caches and unregister it.
  It does not clear Auth/localStorage or reload an in-progress form. An already
  open page continues running its loaded version until normal reload; headers
  cannot retroactively replace code already running or guarantee the first-ever
  request escapes a previously installed offline worker.
- Staging sends `X-Robots-Tag: noindex, nofollow, noarchive` on every path and a
  disallow-all `robots.txt`. Noindex is a crawler instruction, not access control;
  staging must use TEST data. Production does not inherit staging's noindex.
- Fonts Lora, Inter and JetBrains Mono were already bundled with OFL licenses.
  Runtime Google Fonts fetching stays disabled. Deployment verifies the font
  files and self-hosts CanvasKit. No Google Fonts hosts are permitted by CSP.
  CanvasKit's startup `Roboto` fallback slot is mapped to bundled Inter Regular
  in the font manifest, avoiding its otherwise unconditional Google download.

The enforced CSP starts from `default-src 'self'`. Its explicit allowances are:

| Directive | Allowance and reason |
|---|---|
| script-src | Self, `wasm-unsafe-eval` for CanvasKit/QR WebAssembly, jsDelivr and unpkg for the existing QR scanner fallback. No general `unsafe-eval` or inline scripts. |
| style-src | Self and `unsafe-inline`, required for Flutter's runtime layout/style updates. |
| connect-src | Self, local `blob:` reads used by the web gallery picker, the exact selected Supabase HTTPS origin and WSS origin (Auth, APIs, Storage, Realtime), and the two QR decoder CDNs. No Supabase wildcard. |
| img-src | Self, data/blob URLs for selected/generated images, exact Supabase origin for private signed photos/proofs. |
| font-src | Self and data URLs only. |
| worker-src / media-src | Self/blob workers; self/blob camera preview. |
| frame-src | Self/blob and exact Supabase origin for document viewing. |
| object-src / frame-ancestors | None: block plugin embeds and framing of the app. |
| base-uri / form-action | Self only. HTTPS subresources enforced with upgrade-insecure-requests. |

The two scanner CDNs are the conservative compatibility exception; their
permissions are not needed by the fonts. Test camera scanning on the actual HTTPS
site, including a browser without native BarcodeDetector. If the Flutter engine
needs fallback glyphs outside these bundled fonts, test that text before release;
do not broadly allow remote fonts to silence a console warning.

Other headers: `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`,
`Referrer-Policy: no-referrer`, HSTS (one year, no includeSubDomains), and a
Permissions Policy allowing same-origin camera but disabling microphone,
geolocation and payment. No COEP/COOP restriction is introduced. See
[Cloudflare header matching and limits](https://developers.cloudflare.com/workers/static-assets/headers/).

The scanner checks recognized Supabase secret/service-role keys, PEM private
keys, service-account JSON, credential-bearing database URLs, AWS/Resend keys,
and private configuration/signing filenames. Repository scanning includes ignored
local files; generated SDK/dependency caches and Git internals are excluded.
Both final web directories are separately scanned without those exclusions.
Known synthetic test fixtures are exempt only in the repository scan. This is a
release gate, not proof that every possible secret encoding or Git-history leak
has been found. Nothing except the selected public build directory is uploaded.

## Post-deploy smoke tests

1. Open the actual staging URL in a fresh browser profile. Confirm Home renders,
   fonts look correct, and Network has no Google Fonts requests or CSP errors.
2. Open and refresh `/student/request`, `/student/status`, `/auth/reset-password`,
   and a staff subpage. Signed-out staff routes must still require login; refresh
   must not bypass roles or reveal student/staff data.
3. Use DevTools Network to inspect `/`, `/student/status`, `index.html`,
   `flutter_bootstrap.js`, `main.dart.js` and `flutter_service_worker.js`:
   `Cache-Control: no-store, max-age=0`, CSP/security headers present. Staging also
   has X-Robots-Tag. A missing script must never execute the SPA HTML as JavaScript.
4. Student: load all form lists; send a code to a TEST address; verify, submit,
   save the reference, check status, list/upload/view/remove a small proof file.
   Confirm normal CORS preflight succeeds only for configured origins. From an
   unapproved origin it must fail with no allow-origin header.
5. Staff: login, forced-change-password if applicable, refresh to restore the
   session; test Forgot password and an Admin-sent password reset. Both emailed
   links must stay on the intended environment's `/auth/reset-password` page.
6. On synthetic requests, exercise PIN verify/approve/final-confirm, hold and
   resolve, rejection/resubmission, QR verification and release. Test disabled
   staff and unauthorized roles. See [panel script](panel_test_script.md).
7. Open the bell, confirm Realtime updates, view a signed profile photo and proof.
   Test camera QR scanning and manual reference entry over HTTPS, download QR
   PNG and CSV, and confirm the phone layout remains usable.
8. Redeploy staging. Reload an existing tab normally with DevTools cache **on**:
   new headers/bootstrap must arrive. Also test a profile with the older Flutter
   service worker installed. After its update and normal reload, the old Flutter
   caches/registration should be gone; Auth and unsaved forms must not be forcibly
   cleared. Already-open tabs are not force-reloaded during approval work.
9. After production is provisioned, repeat on production with controlled accounts.
   Inspect Network: all Supabase requests must target the fresh production
   project, never TEST. Confirm staging noindex is absent there.

## Rollback

Record the deployment/version ID printed by Wrangler before each release. List
deployments and roll back to a known-good **same-environment** version:

```powershell
npx.cmd --yes wrangler@4.177.0 deployments list --env staging
npx.cmd --yes wrangler@4.177.0 rollback VERSION_ID --env staging
# Later, for production only:
npx.cmd --yes wrangler@4.177.0 deployments list --env production
npx.cmd --yes wrangler@4.177.0 rollback VERSION_ID --env production
```

Replace `VERSION_ID` with the selected previous version; do not type that literal.
The Cloudflare dashboard's Worker > Deployments > Rollback is also available.
This restores that deployment's static assets and headers, not the Supabase
database or Edge Functions. The first deployment has no earlier version: retain
the last known-good source revision and rebuild it for the same target. Reload
and repeat route/cache/auth smoke tests. Avoid rolling back to an older version
that still enables Flutter's offline cache. Existing tabs may need a normal
reload after a rollback; do not erase browser sessions as a routine fix. See
[Cloudflare rollback guidance](https://developers.cloudflare.com/workers/versions-and-deployments/rollbacks/).
