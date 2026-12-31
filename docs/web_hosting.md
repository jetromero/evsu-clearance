# Web hosting

The current deployment uses Cloudflare Workers Static Assets. Follow
[Cloudflare deployment](cloudflare_deployment.md).

For password reset, invitations, staff email changes, Supabase Auth URL settings,
and email templates, follow [Staff account recovery](staff_account_recovery.md).

The former Cloudflare Pages setup is obsolete. Do not copy its host into Auth,
Edge Function secrets, templates, or public build configuration. Each environment
has one `PUBLIC_SITE_URL` in `env/web.<environment>.json`.
