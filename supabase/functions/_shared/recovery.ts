import { type Clients, HttpError, optionalUuid, readBody, requireActor } from "./platform.ts";

// Keep this exact URL in sync with the Flutter constant and Auth redirect allowlist.
export const passwordResetRedirect = "ph.edu.evsu.clearance://auth/reset-password";

// Admin-sent mail needs a server-owned destination. Set this to the website's
// reset page for web deployments; keep native behavior when it is unset.
export function staffPasswordResetRedirect(
  configured = Deno.env.get("STAFF_PASSWORD_RESET_REDIRECT"),
): string {
  if (!configured) return passwordResetRedirect;
  try {
    const url = new URL(configured);
    const local = ["localhost", "127.0.0.1", "[::1]"].includes(url.hostname);
    if (
      (url.protocol === "https:" || (url.protocol === "http:" && local)) &&
      url.pathname === "/auth/reset-password" && !url.username && !url.password &&
      !url.search && !url.hash
    ) return url.href;
  } catch { /* Fail closed on a server configuration mistake. */ }
  throw new HttpError(503, "Password reset is not configured. Contact the project administrator.");
}

export async function resetStaffPassword(
  req: Request,
  clients: Clients,
): Promise<Record<string, unknown>> {
  await requireActor(req, clients, true);
  const body = await readBody(req);
  const id = optionalUuid(body.profile_id, "staff account");
  if (!id) throw new HttpError(400, "Choose a staff account.");
  const { data: target, error } = await clients.admin.from("profiles")
    .select("id,role,is_active").eq("id", id).maybeSingle();
  if (error) throw new HttpError(503, "Could not load the account. Please try again.");
  if (!target?.is_active || !["staff", "registrar"].includes(target.role)) {
    throw new HttpError(
      403,
      "Choose an active Signatory or Registrar account. Reactivate inactive accounts first.",
    );
  }
  // Look up the Auth address; never trust an email or redirect supplied by Flutter.
  const { data, error: userError } = await clients.admin.auth.admin.getUserById(id);
  if (userError || !data.user?.email) {
    throw new HttpError(
      503,
      "Could not find the staff sign-in account. Contact the project administrator.",
    );
  }
  // The service client uses implicit flow: a link sent by an Admin can be opened
  // on the staff member's phone without a PKCE verifier on the Admin's device.
  // Existing confirmed users need recovery mail, not inviteUserByEmail.
  const { error: mailError } = await clients.admin.auth.resetPasswordForEmail(data.user.email, {
    redirectTo: staffPasswordResetRedirect(),
  });
  if (mailError) {
    throw new HttpError(
      503,
      "Could not send the reset email. Wait a minute and retry. If it continues, check Supabase email/SMTP settings.",
    );
  }
  return { sent: true };
}

export async function completePasswordRecovery(
  req: Request,
  clients: Clients,
): Promise<Record<string, unknown>> {
  const actor = await requireActor(req, clients);
  if (!actor.is_recovery) {
    throw new HttpError(403, "Open a fresh password reset email before setting a new password.");
  }
  const body = await readBody(req);
  const next = body.new_password;
  if (
    typeof next !== "string" || next.length < 12 || next.length > 128 ||
    !/[a-z]/.test(next) || !/[A-Z]/.test(next) || !/[0-9]/.test(next) ||
    !/[^a-zA-Z0-9\s]/.test(next)
  ) {
    throw new HttpError(
      400,
      "Use 12–128 characters with uppercase, lowercase, a number, and a symbol.",
    );
  }
  // The validated recovery token chooses the account. There is no caller-supplied ID.
  const { error: passwordError } = await clients.admin.auth.admin.updateUserById(actor.id, {
    password: next,
  });
  if (passwordError) {
    throw new HttpError(
      400,
      "Password update was not accepted. Choose a different strong password and try again.",
    );
  }
  const { data, error } = await clients.admin.from("profiles")
    .update({ must_change_password: false }).eq("id", actor.id).eq("is_active", true)
    .select("id").maybeSingle();
  if (error || !data) {
    throw new HttpError(
      503,
      "Your password changed, but setup could not finish. Sign in with the new password and finish the required password setup, or contact your Admin.",
    );
  }
  // Recovery sessions remain restricted by RLS until a fresh password sign-in.
  return { changed: true };
}
