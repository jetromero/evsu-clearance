# Host EVSU Clearance on Cloudflare Pages

These steps publish the Flutter website. Supabase continues to run the database,
Auth, private files and Edge Functions. Nothing was deployed by this change.
Use the domain root, for example `https://evsu-clearance.pages.dev`.
Replace that example with the actual address Cloudflare assigns you everywhere below.

## 1. Create the free Pages project

Open PowerShell in this project. Install Node.js LTS if `npx.cmd` is unavailable,
then sign in to a Cloudflare account and create a **Pages** Direct Upload project:

```powershell
npx.cmd wrangler login
npx.cmd wrangler pages project create evsu-clearance --production-branch main
```

Keep the assigned `https://...pages.dev` address. This uses the free Pages plan
and a free pages.dev subdomain; a purchased custom domain is optional. Direct
Upload builds on your computer. It cannot later be converted to Git integration
without creating another project. Cloudflare currently also promotes Workers
for new sites; these commands deliberately select Pages, as requested.
See [Direct Upload](https://developers.cloudflare.com/pages/get-started/direct-upload/)
and [Pages limits](https://developers.cloudflare.com/pages/platform/limits/).

## 2. Configure Supabase Auth links

In Supabase, open **Authentication > URL Configuration** and set:

| Setting | Value |
| --- | --- |
| Site URL | `https://evsu-clearance.pages.dev` |
| Redirect URL | `https://evsu-clearance.pages.dev/auth/reset-password` |
| Optional local test redirect | `http://localhost:7357/auth/reset-password` |
| Keep the Android redirect | `ph.edu.evsu.clearance://auth/reset-password` |

If using a custom domain, make it the Site URL and add its exact reset URL. Keep
the pages.dev reset URL only if that address should also work. Avoid wildcard
production redirects. If testing a preview deployment, explicitly allow its exact
origin and reset URL; a preview is a separate website/browser storage origin.
The local `supabase/config.toml` does **not** update hosted Dashboard settings.
[Supabase redirect configuration](https://supabase.com/docs/guides/auth/redirect-urls).

In **Authentication > Email templates**, retain `{{ .ConfirmationURL }}` as the
link for both **Reset password** and **Invite user**. Do not replace it with a
bare Site URL: that would skip the one-time verification. Configure Auth's custom
SMTP so messages reach real staff addresses, and disable email-provider link
tracking that rewrites authentication links. Auth email uses Supabase SMTP;
student OTP and notification mail use the existing shared Resend/SMTP module.
[Email templates](https://supabase.com/docs/guides/auth/auth-email-templates).

How the existing account workflow works:

- Create staff still gives the Admin a temporary password and requires the staff
  member to change it. It has not been changed to automatic email invitations.
- Admin **Reset password / resend invite** sends a recovery/setup link to the
  existing account. Set the server redirect in step 3 so this opens the website.
- **Forgot password?** uses Supabase Auth directly, with its built-in browser
  CORS and rate limits. Open the email in the same browser/profile and on the same
  site where it was requested: this flow uses PKCE. An Admin-sent reset does not
  depend on the Admin's browser and can be opened by the recipient elsewhere.
- A Supabase invitation landing on the Site URL is now recognized and routed to
  password setup. A matching active staff profile is still required; an Auth-only
  invite does not grant access. Use the app's account creation workflow normally.
- Expired/reused links show a safe error. Refreshing the reset page restores the
  recovery session instead of trying to exchange an empty callback again.

## 3. Apply the migration and configure Edge Functions

First apply existing migrations through 028 if this project has not received
them. In the Supabase SQL editor run the complete file
`supabase/migrations/202612260029_public_endpoint_limits.sql` once. It adds a
service-only rate-limit RPC and hourly removal of hashed-IP events older than one
day. It does not alter requests, lookup formats, roles or approvals.

Link the CLI to the correct Supabase project, then set these **Edge Function
secrets**, replacing the example address:

```powershell
npx.cmd supabase login
npx.cmd supabase link --project-ref YOUR_SUPABASE_PROJECT_REF
npx.cmd supabase secrets set ALLOWED_WEB_ORIGINS=https://evsu-clearance.pages.dev STAFF_PASSWORD_RESET_REDIRECT=https://evsu-clearance.pages.dev/auth/reset-password
```

`ALLOWED_WEB_ORIGINS` is a comma-separated list of exact origins, with no path,
trailing slash or `*`. For local testing only, append `http://localhost:7357`.
Never allow arbitrary `*.pages.dev` websites. Unlisted browser origins are denied
before privileged clients run. Native requests without Origin still work and
must pass their normal authorization and rate checks. CORS is not authentication.

Keep the existing `STUDENT_VERIFICATION_SECRET` (at least 32 random characters),
email provider credentials and worker secrets in Supabase. Do not rotate a working
student secret during this deployment; doing so invalidates outstanding OTP/token
hashes and resets IP hash identities. If this is a new installation, create the
secret and email settings using `docs/student_identity_setup.md` and
`docs/email_setup.md`. The built-in service-role environment variable is available
only inside Supabase; do not copy it into Flutter, Cloudflare assets or the repo.

Deploy all browser functions so they receive the shared CORS/security updates:

```powershell
$browserFunctions = @(
  'admin-create-staff', 'admin-set-staff-active', 'complete-password-change',
  'admin-reset-staff-password', 'complete-password-recovery', 'admin-test-email',
  'request-approval-pin', 'student-send-otp', 'student-verify-otp',
  'student-submit-request', 'student-check-status', 'student-find-references',
  'request-attachments'
)
foreach ($functionName in $browserFunctions) {
  npx.cmd supabase functions deploy $functionName
  if ($LASTEXITCODE -ne 0) { throw "Deployment failed: $functionName" }
}
```

`verify_jwt=false` is intentional in `supabase/config.toml`: OPTIONS must reach
the handler without a session, and student requests have no account. Staff
handlers validate the bearer token with Auth and check the active profile. Uploads
validate either the reference or staff access. Do not remove those checks.
`login-alert`, `send-notifications` and `cleanup-request-attachments` are
server-only workers using worker-secret authorization; the browser does not call
them. Deploy them as described in their existing setup guides if not already live.

## 4. Build and check the release locally

If `env/web.json` does not exist, copy `env/web.example.json` to that filename.
Enter only the public Supabase URL and publishable/legacy anon key. The setting
name remains `SUPABASE_ANON_KEY` for either public key type.

```powershell
flutter pub get
flutter analyze
python tool/check_release_secrets.py --repo
python tool/check_release_secrets.py --history
powershell -NoProfile -ExecutionPolicy Bypass -File tool/build_web.ps1
```

The helper rejects service/user keys and extra JSON keys before compilation,
copies only two public values into `.dart_tool/public_config.json`, builds local
CanvasKit resources, adds a CSP restricted to your Supabase project, and scans
`build/web`. No `.env` is declared as a Flutter asset. Only `build/web` is public;
never upload the project root. The scanner prints paths/reasons, never secret
values; it checks known formats, not every possible arbitrary password. Its repo
audit explicitly distinguishes the existing synthetic test fixtures from real keys.

Headers include CSP, anti-framing, MIME-sniffing protection, no-referrer, HTTPS
HSTS, camera limited to this site, and no microphone/location/payment permissions.
The CSP permits the scanner's jsDelivr/unpkg decoders and WebAssembly, inline CSS
required by Flutter, fonts.gstatic.com for Flutter's fallback glyphs, private
image URLs, and Supabase WebSockets. It does not allow
arbitrary script origins or JavaScript `unsafe-eval`. No cross-origin isolation
headers are added, to preserve existing file viewing and browser integrations.
Headers are generated into `build/web/_headers`; a direct `flutter build web`
alone supplies only baseline headers, so use the helper for production.
Cloudflare [applies `_headers` to static responses](https://developers.cloudflare.com/pages/configuration/headers/).

## 5. Upload to Pages

```powershell
npx.cmd wrangler pages deploy build/web --project-name evsu-clearance --branch main
```

Open the **production** address (not the unique preview link), then run the tests
below. Rebuild and run the same deployment command for later updates. Uploading
through the Pages dashboard is also supported, but upload the **contents of
build/web**, with `index.html`, `_headers` and `_redirects` at the top level.

The existing `_redirects` contains `/* /index.html 200`. There is no top-level
`404.html`. Pages serves the app for nested routes so browser refresh works;
Flutter shows its own Page not found screen for unknown routes. Do not add a
top-level `404.html`, which disables Pages' built-in fallback.
[Pages SPA routing](https://developers.cloudflare.com/pages/configuration/serving-pages/#single-page-application-spa-rendering).
Caching revalidates files on updates; the release does not install an offline
service worker. Supabase and your email provider have their own free quotas and
are separate from free static hosting.

## What to test before sharing the address

1. Open `/student/status`, `/auth/reset-password`, and a staff deep link directly;
   refresh each. Expect the app, not a host 404. Check Back/Forward and an unknown
   route. Confirm `main.dart.js` and CanvasKit return real JS/WASM, not HTML.
2. On the deployed site, use Admin create staff, reset/setup email, a student OTP,
   Check Status, PIN send, proof upload/list/remove and staff file preview. Browser
   DevTools should show successful OPTIONS requests and no CORS/CSP errors.
3. Try an unlisted Origin (example below): expect 403 and **no**
   Access-Control-Allow-Origin. The allowed origin must appear exactly, even on
   an error response; never `*`. An OPTIONS request needs no authorization.
4. Test Forgot password in the same browser/profile, Admin-sent reset in another
   browser, a fresh invite for an active test profile, a reused/expired link, and
   refreshing after a valid callback. Save the new password and sign in afresh.
   Normal staff sessions must not gain access to recovery-only operations.
5. In a staging Supabase project, submit `website: "bot"` to student endpoints and
   uploads: no email, request or file is created. Repeat malformed JSON with a
   stable IP: its budget is still spent. Missing trusted IP fails closed.
6. Existing protections still apply: OTP 60-second resend, 3 sends/email/hour,
   10 sends/IP/hour, five code attempts, single-use verification token; five
   failed references/device or IP/15 minutes. All lookup failures stay generic.
   The additional attempt budgets per IP/15 minutes are send 30, verify 60,
   submit/resubmit 20, reference recovery 10, and lookup 60. Upload operations
   retain 60/IP/15 minutes. Test expiry and a different IP; users on one campus
   network share an IP budget, so coordinate test traffic.
7. Inspect the document response headers and console. Test private JPG/PNG/PDF
   previews, CSV and QR downloads, camera scan (HTTPS), manual QR entry, and bell
   Realtime updates. Check the rendered fonts and icons. An iframe must be blocked.
8. Confirm the release scanner passes and no `.env`, service-account file, secret
   key, or database credential appears in `build/web/assets`. Public Supabase keys
   are expected to be readable. Browser code can never be a place to hide secrets.

Preflight checks (replace both example origins/project):

```powershell
curl.exe -i -X OPTIONS "https://YOUR_PROJECT.supabase.co/functions/v1/student-send-otp" -H "Origin: https://evsu-clearance.pages.dev" -H "Access-Control-Request-Method: POST" -H "Access-Control-Request-Headers: authorization,apikey,content-type,x-client-info"
curl.exe -i -X OPTIONS "https://YOUR_PROJECT.supabase.co/functions/v1/admin-create-staff" -H "Origin: https://unlisted.invalid" -H "Access-Control-Request-Method: POST"
curl.exe -I "https://evsu-clearance.pages.dev/student/status"
```

Automated regression commands:

```powershell
flutter test test/password_recovery_test.dart test/public_supabase_settings_test.dart
python tool/test_release_secrets.py
python tool/test_web_hosting.py
Push-Location supabase/functions
../../.dart_tool/deno-editor/deno.exe task check
../../.dart_tool/deno-editor/deno.exe task test
Pop-Location
```

The Deno path uses the project's existing local installation; `deno task check`
and `deno task test` also work if Deno is on PATH. Database regression tests use
the isolated local PostgreSQL harness, never the hosted database. Real email,
managed-ingress IP behavior, Cloudflare headers and camera tests must also be
checked after deployment; local mocks cannot verify those services.
