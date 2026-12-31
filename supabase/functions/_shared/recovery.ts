import { type Clients, HttpError, optionalUuid, readBody, requireActor } from "./platform.ts";
import { staffPasswordResetRedirect } from "./public_site.ts";
import { staffFailure } from "./staff_diagnostics.ts";
export { staffPasswordResetRedirect } from "./public_site.ts";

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
  if (error) {
    await staffFailure(clients, "admin_reset", "load_profile", error);
    throw new HttpError(503, "Could not load the account. Please try again.");
  }
  if (!target?.is_active || !["staff", "registrar"].includes(target.role)) {
    throw new HttpError(
      403,
      "Choose an active Signatory or Registrar account. Reactivate inactive accounts first.",
    );
  }
  // Look up the Auth address; never trust an email or redirect supplied by Flutter.
  const { data, error: userError } = await clients.admin.auth.admin.getUserById(id);
  if (userError || !data.user?.email) {
    await staffFailure(clients, "admin_reset", "load_auth_user", userError);
    throw new HttpError(
      503,
      "Could not find the staff sign-in account. Contact the project administrator.",
    );
  }
  // Both templates use TokenHash; no browser-local PKCE verifier is involved.
  let redirectTo: string;
  try { redirectTo = staffPasswordResetRedirect(); } catch (error) {
    await staffFailure(clients, "admin_reset", "configuration", { code: "invalid_public_site_url" });
    throw error;
  }
  const { error: mailError } = await clients.admin.auth.resetPasswordForEmail(data.user.email, {
    redirectTo,
  });
  if (mailError) {
    await staffFailure(clients, "admin_reset", "send_email", mailError);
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
    await staffFailure(clients, "complete_recovery", "update_auth_password", passwordError);
    throw new HttpError(
      400,
      "Password update was not accepted. Choose a different strong password and try again.",
    );
  }
  const { data, error } = await clients.admin.from("profiles")
    .update({ must_change_password: false }).eq("id", actor.id).eq("is_active", true)
    .select("id").maybeSingle();
  if (error || !data) {
    await staffFailure(clients, "complete_recovery", "update_profile", error);
    throw new HttpError(
      503,
      "Your password changed, but setup could not finish. Sign in with the new password and finish the required password setup, or contact your Admin.",
    );
  }
  // Recovery sessions remain restricted by RLS until a fresh password sign-in.
  return { changed: true };
}
