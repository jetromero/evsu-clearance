import {
  type Clients,
  HttpError,
  optionalUuid,
  readBody,
  requireActor,
  requiredText,
} from "./platform.ts";

function temporaryPassword(): string {
  // 192 random bits plus guaranteed character classes for common Auth policies.
  const bytes = crypto.getRandomValues(new Uint8Array(24));
  return "Aa1!" + Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}

export async function createStaff(
  req: Request,
  clients: Clients,
): Promise<Record<string, unknown>> {
  await requireActor(req, clients, true);
  const body = await readBody(req);
  const name = requiredText(body, "full_name", 150);
  const email = requiredText(body, "email", 254).toLowerCase();
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    throw new HttpError(400, "Enter a valid email address.");
  }
  // Check the school policy before creating anything in Auth. The database
  // trigger also rechecks it if an Admin changes the list during this operation.
  const { data: policy, error: policyError } = await clients.admin.from("app_settings")
    .select("value").eq("key", "allowed_staff_email_domains").maybeSingle();
  if (policyError || !Array.isArray(policy?.value)) {
    throw new HttpError(503, "Could not check allowed staff email domains. Contact your Admin.");
  }
  if (!policy.value.includes(email.split("@")[1])) {
    throw new HttpError(400, "Use an email address from an allowed staff email domain.");
  }
  const role = body.role ?? "staff";
  if (role !== "staff" && role !== "registrar") {
    throw new HttpError(400, "Choose Signatory or Registrar. Admins are created manually.");
  }
  const positionId = optionalUuid(body.position_id, "position");
  const departmentId = optionalUuid(body.department_id, "department");
  if (role === "staff") {
    if (!positionId) throw new HttpError(400, "Choose a position for the signatory.");
    const { data: position, error } = await clients.admin.from("positions")
      .select("id,is_active,is_department_scoped").eq("id", positionId).maybeSingle();
    if (error) throw new HttpError(503, "Could not check the position. Please try again.");
    if (!position?.is_active) throw new HttpError(400, "Choose an active position.");
    if (position.is_department_scoped && !departmentId) {
      throw new HttpError(400, "Department Head requires a department.");
    }
  } else if (positionId) {
    throw new HttpError(400, "Registrar accounts do not use a signatory position.");
  }
  if (departmentId) {
    const { data, error } = await clients.admin.from("departments").select("id,is_active")
      .eq("id", departmentId).maybeSingle();
    if (error) throw new HttpError(503, "Could not check the department. Please try again.");
    if (!data?.is_active) throw new HttpError(400, "Choose an active department.");
  }
  const password = temporaryPassword();
  const { data: created, error: createError } = await clients.admin.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
  });
  if (createError || !created.user) {
    throw new HttpError(
      400,
      "Account could not be created. The email may already be registered or the Auth password policy may need checking.",
    );
  }
  const { error: profileError } = await clients.admin.from("profiles").insert({
    id: created.user.id,
    full_name: name,
    email,
    role,
    position_id: positionId,
    department_id: departmentId,
    is_active: true,
    must_change_password: true,
  });
  if (profileError) {
    // Auth and Postgres are separate APIs: compensate rather than leave a usable
    // half-created account. A profile-less Auth user has no staff permissions.
    const { error: cleanupError } = await clients.admin.auth.admin.deleteUser(created.user.id);
    if (cleanupError) {
      await clients.admin.auth.admin.updateUserById(created.user.id, { ban_duration: "876000h" });
      throw new HttpError(
        500,
        "Account setup failed. An incomplete Auth account may remain; ask the project owner to remove it before retrying.",
      );
    }
    throw new HttpError(
      500,
      "Account setup failed and the incomplete account was removed. Check the database migration and try again.",
    );
  }
  // Only the verified Admin receives this one-time credential. It is never
  // stored in profiles, logged, or sent to a notification service.
  return { id: created.user.id, email, temporary_password: password };
}

export async function setStaffActive(
  req: Request,
  clients: Clients,
): Promise<Record<string, unknown>> {
  const actor = await requireActor(req, clients, true);
  const body = await readBody(req);
  const id = optionalUuid(body.profile_id, "staff account");
  if (!id || typeof body.is_active !== "boolean") {
    throw new HttpError(400, "Choose an account and active status.");
  }
  if (id === actor.id) throw new HttpError(403, "You cannot deactivate your own account.");
  const active = body.is_active;
  const { data: target, error } = await clients.admin.from("profiles").select("id,role")
    .eq("id", id).maybeSingle();
  if (error) throw new HttpError(503, "Could not load the account. Please try again.");
  if (!target || !["staff", "registrar"].includes(target.role)) {
    throw new HttpError(403, "Only Signatory and Registrar accounts can be managed here.");
  }

  // Fail closed across the two systems: disable database access BEFORE banning
  // Auth; remove the ban BEFORE restoring database access. Repeating is safe.
  if (active) {
    const { error: authError } = await clients.admin.auth.admin.updateUserById(id, {
      ban_duration: "none",
    });
    if (authError) {
      throw new HttpError(
        503,
        "Could not restore sign-in. The account remains inactive; please retry.",
      );
    }
  }
  const { data: updated, error: updateError } = await clients.admin.from("profiles")
    .update({ is_active: active }).eq("id", id).in("role", ["staff", "registrar"])
    .select("id").maybeSingle();
  if (updateError || !updated) {
    throw new HttpError(
      503,
      "Could not update account access. Refresh the staff list and try again.",
    );
  }
  if (!active) {
    const { error: authError } = await clients.admin.auth.admin.updateUserById(id, {
      ban_duration: "876000h",
    });
    if (authError) {
      throw new HttpError(
        503,
        "Database access is disabled, but blocking Auth sign-in failed. Retry deactivation to finish.",
      );
    }
  }
  return { id, is_active: active };
}

export async function completePasswordChange(
  req: Request,
  clients: Clients,
): Promise<Record<string, unknown>> {
  const actor = await requireActor(req, clients);
  if (!actor.must_change_password) {
    throw new HttpError(409, "Password setup is already complete. Please sign in again.");
  }
  const body = await readBody(req);
  // Passwords are never trimmed: spaces may be intentional.
  const current = body.current_password;
  const next = body.new_password;
  if (typeof current !== "string" || current.length < 1 || current.length > 128) {
    throw new HttpError(400, "Enter your current password.");
  }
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
  if (next === current) {
    throw new HttpError(400, "Choose a different password from your current one.");
  }
  // Verify the current credential against Auth. The email comes from the
  // verified token's user, never from the caller's body or profile metadata.
  const verifier = clients.passwordClient();
  const { data: signedIn, error: verifyError } = await verifier.auth.signInWithPassword({
    email: actor.email,
    password: current,
  });
  if (verifyError || signedIn.user?.id !== actor.id) {
    throw new HttpError(400, "Current password could not be verified. Check it and try again.");
  }
  try {
    const { error: passwordError } = await verifier.auth.updateUser({ password: next });
    if (passwordError) {
      throw new HttpError(
        400,
        "Password update was not accepted. Choose a different strong password and try again.",
      );
    }
    // Clear the gate ONLY after Supabase Auth confirms the password update.
    const { data, error } = await clients.admin.from("profiles").update({
      must_change_password: false,
    })
      .eq("id", actor.id).eq("is_active", true).eq("must_change_password", true).select("id")
      .maybeSingle();
    if (error || !data) {
      throw new HttpError(
        503,
        "Your password changed, but setup could not finish. Sign in with the new password and try setup again with another new password.",
      );
    }
    return { changed: true };
  } finally {
    // Close only the extra session used to verify the password. Flutter will
    // clear its own session and ask the user to sign in with the new password.
    await verifier.auth.signOut({ scope: "local" });
  }
}
