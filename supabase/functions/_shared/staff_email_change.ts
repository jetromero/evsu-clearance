import {
  type Clients,
  HttpError,
  optionalUuid,
  readBody,
  requireActor,
  requiredText,
} from "./platform.ts";
import { staffFailure } from "./staff_diagnostics.ts";

export async function changeStaffEmail(req: Request, clients: Clients) {
  const actor = await requireActor(req, clients, true);
  const body = await readBody(req);
  const id = optionalUuid(body.profile_id, "staff account");
  const email = requiredText(body, "email", 254).toLowerCase();
  if (!id || id === actor.id) {
    throw new HttpError(403, "Choose another staff account.");
  }
  // The service-only RPC checks both Auth and profiles, allowed domains, the
  // target role and the Admin. The Auth API's unique constraint also handles races.
  const prepared = await clients.admin.rpc("prepare_staff_email_change", {
    p_actor: actor.id,
    p_profile: id,
    p_email: email,
  });
  if (prepared.error || !prepared.data?.id) {
    await staffFailure(clients, "change_email", "prepare", prepared.error);
    throw new HttpError(
      400,
      "Could not change the email. Use a different address from an allowed staff domain, then refresh and try again.",
    );
  }
  const result = await clients.admin.auth.admin.updateUserById(id, {
    email: prepared.data.email,
    email_confirm: true,
  });
  if (result.error || result.data.user?.email !== prepared.data.email) {
    await staffFailure(clients, "change_email", "update_auth", result.error);
    throw new HttpError(
      503,
      "The email change could not be confirmed. Refresh the staff list before trying again.",
    );
  }
  return { changed: true };
}
