# Staff login and Admin deployment

This phase adds email/password login, mandatory first-login password setup,
separate Staff/Registrar/Admin home screens, and Admin account creation, listing,
deactivation, and reactivation. There is no self-sign-up screen.

New accounts receive a generated temporary password, shown once to the Admin for
private handoff. No invite email is sent, so this path does not require SMTP.
Admins can create Signatory and Registrar accounts. Admin accounts are created
manually. Functions and migrations are prepared locally, **not deployed/applied
to your hosted Supabase project**.

Password recovery is now available as a follow-up: see
[password reset and mobile links](password_recovery_setup.md) for the third
migration, two new functions, updated deployments, and email configuration.
Account creation still shows a temporary password; the Admin can now send a
fresh setup email using **Reset password / resend invite** on the staff row.

## 1. Apply the database migration

Open Supabase â†’ **SQL Editor â†’ New query**.

- If the previous schema was never applied, run the entire
  `supabase/migrations/202610280001_clearance_schema.sql` file once first.
- Then run the entire
  `supabase/migrations/202610280002_staff_account_management.sql` file.
- If the first migration was already applied, run **only the second file**.

The second migration restricts active-status changes to the Edge Function that
also manages Auth sign-in bans. It does not delete existing accounts or data.

Add your real departments in **Table Editor â†’ departments**. Positions were seeded
by the first migration. Department Head requires a department; other accounts
can be campus-wide or have a department affiliation. Academic terms and student
requests are not needed to test staff login.

## 2. Disable public sign-up

In **Authentication â†’ Sign In / Providers**, keep Email/password enabled and turn
off **Allow new users to sign up**. Look for the public-signup switch if the
dashboard wording differs. Admin-created users still use the trusted Admin API.
The included `supabase/config.toml` also disables signup locally, but does not
automatically update hosted Auth settings.

## 3. Log in to the deployment CLI

Node.js is already installed on this computer. Open PowerShell and run:

```powershell
cd C:\Users\jetve\Downloads\evsu-clearance
npx.cmd --yes supabase@latest login
```

Follow the browser/code prompts. This is your Supabase deployment login, separate
from the mobile app's staff login. Never put the CLI token in Flutter's `.env`.

Find your **Project ID / project reference** in Supabase project settings. For a
normal project URL, it is also the part before `.supabase.co`. Use the project
containing the clearance tables.

## 4. Deploy the three functions

Replace `YOUR_PROJECT_REF` in these commands and run from the project root:

```powershell
npx.cmd --yes supabase@latest functions deploy admin-create-staff --project-ref YOUR_PROJECT_REF --use-api --no-verify-jwt
npx.cmd --yes supabase@latest functions deploy admin-set-staff-active --project-ref YOUR_PROJECT_REF --use-api --no-verify-jwt
npx.cmd --yes supabase@latest functions deploy complete-password-change --project-ref YOUR_PROJECT_REF --use-api --no-verify-jwt
```

`--use-api` bundles on Supabase's servers, so Docker is not needed for deployment.
Deploy by name to leave unrelated functions alone.

`--no-verify-jwt` disables the gateway's legacy JWT check. **The handlers still
require a valid signed-in user**: they validate the bearer token with Supabase
Auth `getUser`, then check the current database profile. Admin functions require
an active Admin with completed password setup. This supports newer signing keys
as well as legacy JWTs. Keep those handler checks intact.

Hosted Supabase automatically provides `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and
`SUPABASE_SERVICE_ROLE_KEY` to Edge Functions. The service-role key is read only
inside the functions; you do not need to copy it into Flutter or type it into a
deployment command. See Supabase's [default function secrets](https://supabase.com/docs/guides/functions/secrets)
and [deployment guide](https://supabase.com/docs/guides/functions/deploy).

If a function reports incomplete server configuration, check the project's Edge
Function secrets/legacy API key settings. Do not put server secrets in Flutter's
`.env`. Confirm all three function names appear under **Edge Functions** after
deployment.

## 5. Create the first Admin

1. Open **Authentication â†’ Users â†’ Add user â†’ Create new user**.
2. Set your Admin email and temporary password. Mark the email confirmed / enable
   Auto Confirm when offered.
3. Copy the new Auth user's UUID.
4. Run this in SQL Editor after replacing the UUID, name, and email:

```sql
insert into public.profiles (
  id, full_name, email, role, is_active, must_change_password
) values (
  'PASTE_AUTH_USER_UUID_HERE',
  'Your Admin Name',
  'your-admin-email@example.com',
  'admin', true, true
);
```

Use the exact Auth UUID and email. Do this once; if an Admin profile already
exists, do not insert it again. Passwords belong in Supabase Auth, not SQL or
`profiles`. The Admin also completes the first-login password change.

## 6. Configure and run Flutter

The root `.env` contains only public client configuration:

```dotenv
SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co
SUPABASE_ANON_KEY=YOUR_PUBLIC_PUBLISHABLE_OR_LEGACY_ANON_KEY
PUBLIC_SITE_URL=https://YOUR_PUBLIC_SITE
```

Run:

```powershell
flutter pub get
flutter devices
dart run tool/prepare_public_config.dart
flutter run -d DEVICE_ID --dart-define-from-file=.dart_tool/public_config.json
```

Replace `DEVICE_ID` with your Android phone/emulator ID. Restart the app completely
after changing `.env`. Without configuration, the home screen opens but sign-in
is disabled with an explanation.

## 7. Test the full account lifecycle

1. Tap **Staff Login** and sign in with your Admin temporary credentials.
2. Confirm **Set your password** appears before Admin home. Enter the current
   password, then a different password twice: 12â€“128 characters with uppercase,
   lowercase, a number, and a symbol.
3. After success, sign in again with the new password. Confirm **Admin home**.
4. Tap **Create staff account**, enter name/email, choose **Signatory**, position,
   and department as required. Create the account once.
5. Save the one-time temporary password and share it privately. Use **Show
   password** or **Copy password** before **Done**. It cannot be retrieved later,
   and no email is sent automatically.
6. Sign out and sign in as that staff member. Complete password setup and sign
   in again. Confirm **Staff home** shows the correct position/department.
7. Repeat with account role **Registrar**. Confirm it reaches **Registrar home**
   rather than the Admin staff list.
8. As Admin, deactivate a test staff account. Confirm **Inactive** and that its
   next sign-in is blocked. Existing tokens cannot access clearance data because
   RLS checks the current profile. An already-open app rechecks on resume, token
   changes, and manual account refresh.
9. Reactivate it. Its existing password works again; unfinished first-login setup
   is still required. Historical clearance decisions are kept.

Staff/Registrar homes show account information in this phase. Student requests,
clearance dashboards/actions, self-service password recovery, login alerts, and
notifications will be connected in their respective phases.

## Security and error recovery

Role routing uses the database profile, never editable Auth metadata. Unknown,
inactive, or unreadable profiles cannot enter protected screens. Admin functions
independently check the same permissions; hiding buttons is not the security gate.

The password function validates the current credential, updates Supabase Auth,
and only then clears `must_change_password`. Clients cannot clear that flag. The
app signs out locally after success and requires a fresh login. Account creation
uses Supabase's [server-only Admin API](https://supabase.com/docs/reference/javascript/auth-admin-createuser).
This feature never logs or persists passwords in app data; Supabase handles its
own normal session persistence.

| Situation | What to do |
| --- | --- |
| Account service unavailable | Deploy all three functions to the project used by `.env`. |
| Password update rejected | Check the current password and choose a strong different password. Your configured Supabase password policy still applies. |
| Password changed but setup did not finish | Sign out, sign in with the **new** password, and complete setup using another new password. The account remains gated until the profile update succeeds. |
| No staff profile | Add the matching first-Admin profile. Other profiles are created by the function. |
| Empty department choices | Add real departments in Table Editor. Department Head requires one. |
| Duplicate email / create failed | Check the staff list and Auth users before retrying. Existing accounts are never overwritten. |
| Database access disabled but Auth ban failed | Data access is already blocked. Use the error message's **Retry** action to finish deactivation. |
| Profile creation failed | The function attempts to delete the new Auth user; if cleanup fails, it attempts a ban and reports the incomplete account for owner review. |

Auth and Postgres are separate APIs, so these operations cannot be one database
transaction. Partial failures keep access restricted and return recovery advice.
If the one-time password is lost, the project owner must reset it through trusted
Supabase administration; there is no self-service reset screen in this phase.

## Local checks

From the project root:

```powershell
flutter analyze
flutter test
npx.cmd --yes deno check --config supabase/functions/deno.json supabase/functions/admin-create-staff/index.ts supabase/functions/admin-set-staff-active/index.ts supabase/functions/complete-password-change/index.ts
npx.cmd --yes deno test --config supabase/functions/deno.json supabase/functions/tests/
```

Flutter tests use fake repositories. Edge tests use the real SDK with fake HTTP
responses and do not contact a hosted project. The local Postgres checks also
validate the second migration's permission change; see the isolated database
instructions in `docs/database_schema.md`. Verify actual hosted Auth and mobile
calls after deployment using the manual test steps above.

For password recovery/invites and Admin email changes, use the current
[Staff account recovery deployment guide](staff_account_recovery.md).
