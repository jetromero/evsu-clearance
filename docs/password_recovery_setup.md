# Staff password recovery setup

Use [Staff account recovery and email changes](staff_account_recovery.md) for the
current staging/production configuration, exact templates, SQL, deploy commands,
and tests. It replaces the older PKCE setup instructions.

Reset and invite emails now use Supabase token hashes and a six-digit backup code.
They work in any browser or device. Both templates use the configured Site URL;
run `scripts/configure-staff-auth.ps1` to synchronize it from `PUBLIC_SITE_URL`.
